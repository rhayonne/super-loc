import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/coffre_document_viewer.dart';
import 'package:habitafrance/presentation/widgets/photo_unavailable.dart';
import 'package:habitafrance/presentation/widgets/private_image.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// Références cassées (les 28 fichiers de l'ancien Storage n'existent plus) :
/// l'écran dit « indisponible » au lieu d'un spinner sans fin, d'une erreur
/// technique ou d'un trou invisible.
Future<void> _pump(WidgetTester t, Widget w, {Size? size}) async {
  t.view.physicalSize = size ?? const Size(600, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: w))));
}

PgStorageApi _apiAnswering(int status) => PgStorageApi(
      baseUrl: 'http://gw.test',
      anonKey: 'a',
      tokenProvider: () async => 't',
      client: MockClient((r) async => http.Response(
            jsonEncode({'code': 'forbidden'}),
            status,
            headers: {'content-type': 'application/json'},
          )),
    );

/// Gestionnaire de cache qui échoue tout de suite : un fichier perdu.
class _FailingCacheManager implements BaseCacheManager {
  final requested = <String>[];

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    requested.add(url);
    return Stream.error(HttpException('404 $url'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => dotenv.loadFromString(
        envString: 'DB_TARGET=pg\nSUPA_URL_PG=http://gw.test\nSUP_ANNON_KEY_PG=a',
      ));
  tearDown(() => PgStorageApi.debugOverride = null);

  group('PhotoUnavailable', () {
    testWidgets('assez grand : icône + « Photo indisponible »', (t) async {
      await _pump(t, const SizedBox(width: 240, height: 160, child: PhotoUnavailable()));
      expect(find.text('Photo indisponible'), findsOneWidget);
      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    });

    testWidgets('vignette minuscule : icône seule, sans débordement', (t) async {
      await _pump(t, const SizedBox(width: 40, height: 40, child: PhotoUnavailable()));
      expect(find.text('Photo indisponible'), findsNothing);
      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('lisible par un lecteur d\'écran, même en mode icône seule',
        (t) async {
      final h = t.ensureSemantics();
      await _pump(t, const SizedBox(width: 40, height: 40, child: PhotoUnavailable()));
      expect(find.bySemanticsLabel('Photo indisponible'), findsOneWidget);
      h.dispose();
    });

    testWidgets('libellé personnalisé (signature)', (t) async {
      await _pump(t, const SizedBox(
        width: 200, height: 80, child: PhotoUnavailable(label: 'Signature indisponible')));
      expect(find.text('Signature indisponible'), findsOneWidget);
    });
  });

  group('PrivateImage sur pg avec une référence cassée', () {
    testWidgets('signature disparue (404) → « Signature indisponible »', (t) async {
      PgStorageApi.debugOverride = _apiAnswering(404);
      await _pump(t, const SizedBox(
        width: 240, height: 100, child: PrivateImage(ref: 'doc:signatures/u/old.png')));
      await t.pumpAndSettle();
      expect(find.text('Signature indisponible'), findsOneWidget);
    });

    testWidgets('document du coffre refusé (403) → indisponible, pas de spinner',
        (t) async {
      PgStorageApi.debugOverride = _apiAnswering(403);
      await _pump(t, const SizedBox(
        width: 240, height: 100, child: PrivateImage(ref: 'doc:coffre/u/old.png')));
      await t.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Photo indisponible'), findsOneWidget);
    });

    testWidgets('photo d\'EDL dont la signature d\'URL échoue → « Photo indisponible »',
        (t) async {
      PgStorageApi.debugOverride = _apiAnswering(403);
      await _pump(t, const SizedBox(
        width: 240, height: 100,
        child: PrivateImage(ref: 'doc:etat_de_lieux/9/murs/u/old.jpg')));
      await t.pumpAndSettle();
      expect(find.text('Photo indisponible'), findsOneWidget);
    });

    testWidgets('une signature valide s\'affiche depuis la MÉMOIRE (aucune URL)',
        (t) async {
      final png = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
      http.Request? seen;
      PgStorageApi.debugOverride = PgStorageApi(
        baseUrl: 'http://gw.test',
        anonKey: 'a',
        tokenProvider: () async => 't',
        client: MockClient((r) async {
          seen = r;
          return http.Response.bytes(png, 200);
        }),
      );
      await _pump(t, const SizedBox(
        width: 100, height: 100, child: PrivateImage(ref: 'doc:signatures/u/ok.png')));
      await t.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Signature indisponible'), findsNothing);
      // Lu en flux avec la session (RLS revérifiée), jamais par /sign.
      expect(seen!.url.path, '/storage/v1/object/documents/signatures/u/ok.png');
    });
  });

  group('PublicPhoto', () {
    testWidgets('fichier introuvable sans errorWidget → « Photo indisponible »',
        (t) async {
      await _pump(t, SizedBox(
        width: 240, height: 160,
        child: PublicPhoto(
          url: 'http://gw.test/storage/v1/object/public/photos/a/b.jpg',
          cacheManager: _FailingCacheManager(),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.text('Photo indisponible'), findsOneWidget);
    });

    testWidgets('un errorWidget explicite garde la priorité', (t) async {
      await _pump(t, SizedBox(
        width: 240, height: 160,
        child: PublicPhoto(
          url: 'http://gw.test/storage/v1/object/public/photos/a/b.jpg',
          errorWidget: (_) => const Text('mon repli'),
          cacheManager: _FailingCacheManager(),
        ),
      ));
      await t.pump();
      await t.pump();
      expect(find.text('mon repli'), findsOneWidget);
      expect(find.text('Photo indisponible'), findsNothing);
    });

    testWidgets('sur pg UNE seule requête par photo : l\'original, pas de miniature '
        'puis de repli (aucune 2e erreur en console)', (t) async {
      final cm = _FailingCacheManager();
      await _pump(t, SizedBox(
        width: 240, height: 160,
        child: PublicPhoto(
          url: 'http://gw.test/storage/v1/object/public/photos/a/b.jpg',
          cacheManager: cm,
        ),
      ));
      await t.pump();
      await t.pump();
      expect(cm.requested, ['http://gw.test/storage/v1/object/public/photos/a/b.jpg']);
    });
  });

  group('Visionneuse du coffre', () {
    const doc = DocumentLocataire(
      id: 1,
      ownerId: 'u',
      typeCode: 'rib',
      nomFichier: 'rib.pdf',
      storagePath: 'coffre/u/old.pdf',
      mime: 'application/pdf',
      taille: 10,
    );

    testWidgets('fichier introuvable → message clair + bouton Fermer', (t) async {
      late BuildContext ctx;
      await _pump(t, Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }));
      unawaited(showCoffreDocumentViewer(
        ctx,
        doc,
        download: (_) async => null,
      ));
      await t.pumpAndSettle();
      expect(find.text('Document indisponible : le fichier est introuvable.'),
          findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Fermer'), findsOneWidget);
    });

    testWidgets('exception de téléchargement → même message (pas de spinner infini)',
        (t) async {
      late BuildContext ctx;
      await _pump(t, Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }));
      unawaited(showCoffreDocumentViewer(
        ctx,
        doc,
        download: (_) async => throw Exception('boom'),
      ));
      await t.pumpAndSettle();
      expect(find.text('Document indisponible : le fichier est introuvable.'),
          findsOneWidget);
    });
  });
}

