import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:http/testing.dart';

/// `StorageService` sur la cible **pg** (E8b) : mêmes méthodes publiques
/// qu'avant, mais l'envoi passe par `/storage/v1` du nouveau backend. Aucune
/// instance de Supabase n'existe ici : y toucher ferait échouer le test.
const _gw = 'http://gw.test';

Uint8List _png() => Uint8List.fromList(
      [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4],
    );
Uint8List _pdf() => Uint8List.fromList('%PDF-1.7 x'.codeUnits);
Uint8List _jpeg() => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 5, 6]);

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Faux backend : enregistre les requêtes et répond selon [route].
class _Fake {
  final calls = <http.Request>[];
  Map<String, dynamic> lastUploadUrlBody = {};
  String bucket = 'photos';
  String path = 'chambres/u1/serveur.png';
  http.Response? Function(http.Request)? route;

  PgStorageApi get api => PgStorageApi(
        baseUrl: _gw,
        anonKey: 'anon',
        tokenProvider: () async => 'tok',
        client: MockClient((r) async {
          calls.add(r);
          final custom = route?.call(r);
          if (custom != null) return custom;
          if (r.url.path == '/storage/v1/object/upload-url') {
            lastUploadUrlBody = jsonDecode(r.body) as Map<String, dynamic>;
            return _json({
              'url': 'http://s3.test/incoming/x',
              'headers': {'content-type': lastUploadUrlBody['content_type']},
              'ticket': 'tk',
              'bucket': bucket,
              'path': path,
            });
          }
          if (r.method == 'PUT') return http.Response('', 200);
          if (r.url.path == '/storage/v1/object/commit') {
            return _json({
              'bucket': bucket,
              'path': path,
              if (bucket == 'photos')
                'public_path': '/storage/v1/object/public/photos/$path',
            });
          }
          return http.Response('?', 500);
        }),
      );
}

void main() {
  late _Fake fake;

  setUp(() {
    dotenv.loadFromString(
      envString: 'DB_TARGET=pg\nSUPA_URL_PG=$_gw/\nSUP_ANNON_KEY_PG=anon',
    );
    fake = _Fake();
    PgStorageApi.debugOverride = fake.api;
  });
  tearDown(() => PgStorageApi.debugOverride = null);

  group('upload() sur pg', () {
    test('photo publique → URL publique du gateway (même forme que Supabase)',
        () async {
      final url = await StorageService.upload(
        bytes: _png(),
        filename: 'ma photo.PNG',
        folder: 'chambres',
      );
      expect(url, '$_gw/storage/v1/object/public/photos/chambres/u1/serveur.png');
      // …et `delete` sait en extraire le chemin (même marqueur qu'avant).
      expect(fake.lastUploadUrlBody['folder'], 'chambres');
      expect(fake.lastUploadUrlBody['content_type'], 'image/png');
    });

    test('le type vient des OCTETS, pas de l\'extension', () async {
      await StorageService.upload(
        bytes: _jpeg(),
        filename: 'faux.png',
        folder: 'chambres',
      );
      expect(fake.lastUploadUrlBody['content_type'], 'image/jpeg');
    });

    test('photo d\'EDL → référence doc:<chemin du serveur>', () async {
      fake
        ..bucket = 'documents'
        ..path = 'etat_de_lieux/5/murs/u1/abc.jpg';
      final ref = await StorageService.upload(
        bytes: _jpeg(),
        filename: 'mur.jpg',
        folder: 'etat_de_lieux/5/murs',
      );
      expect(ref, 'doc:etat_de_lieux/5/murs/u1/abc.jpg');
      expect(fake.lastUploadUrlBody['folder'], 'etat_de_lieux/5/murs');
    });

    test('gif refusé SANS appel réseau, avec une phrase claire', () async {
      await expectLater(
        StorageService.upload(
          bytes: Uint8List.fromList('GIF89a'.codeUnits + [1, 2]),
          filename: 'a.gif',
          folder: 'chambres',
        ),
        throwsA(isA<PgStorageException>()
            .having((e) => e.message, 'message', contains('Format non accepté'))),
      );
      expect(fake.calls, isEmpty);
    });

    test('> 4 Mo non décodables : la compression les rend tels quels, le format '
        'les refuse SANS appel réseau', () async {
      final big = Uint8List(5 * 1024 * 1024);
      await expectLater(
        StorageService.upload(bytes: big, filename: 'x.jpg', folder: 'chambres'),
        throwsA(isA<PgStorageException>()),
      );
      expect(fake.calls, isEmpty);
    });

    test('vraie photo > 4 Mo : recompressée en JPEG ≤ 4 Mo AVANT upload-url '
        '(taille déclarée = taille du corps envoyé)', () async {
      final noisy = img.noise(img.Image(width: 3200, height: 2400), 80);
      final big = Uint8List.fromList(img.encodeJpg(noisy, quality: 100));
      expect(big.length, greaterThan(4 * 1024 * 1024));
      Uint8List? put;
      fake.route = (r) {
        if (r.method == 'PUT') put = r.bodyBytes;
        return null;
      };
      await StorageService.upload(bytes: big, filename: 'IMG.heic.jpg', folder: 'chambres');
      expect(put, isNotNull);
      expect(put!.length, lessThanOrEqualTo(4 * 1024 * 1024));
      expect(fake.lastUploadUrlBody['size'], put!.length);
      expect(fake.lastUploadUrlBody['content_type'], 'image/jpeg');
    });

    test('erreur du serveur → PgStorageException, et userMessage la reprend',
        () async {
      fake.route = (r) => r.url.path.endsWith('/upload-url')
          ? _json({'code': 'file_too_large', 'max_bytes': 10485760}, 413)
          : null;
      Object? err;
      try {
        await StorageService.upload(
          bytes: _png(),
          filename: 'a.png',
          folder: 'chambres',
        );
      } catch (e) {
        err = e;
      }
      expect(err, isA<PgStorageException>());
      expect(userMessage(err!), contains('10 Mo maximum'));
    });
  });

  group('uploadDocument() sur pg', () {
    test('coffre : dossier déduit du chemin, le chemin du SERVEUR est rendu',
        () async {
      fake
        ..bucket = 'documents'
        ..path = 'coffre/u1/serveur.pdf';
      final ref = await StorageService.uploadDocument(
        bytes: _pdf(),
        path: 'coffre/u1/client-aurait-choisi.pdf',
        contentType: 'application/pdf',
      );
      expect(ref, 'doc:coffre/u1/serveur.pdf');
      expect(fake.lastUploadUrlBody['folder'], 'coffre');
      expect(fake.lastUploadUrlBody['content_type'], 'application/pdf');
    });

    test('copie de signature dans l\'EDL : dossier etat_de_lieux/<id>/signatures',
        () async {
      fake
        ..bucket = 'documents'
        ..path = 'etat_de_lieux/42/signatures/u1/h.png';
      final ref = await StorageService.uploadDocument(
        bytes: _png(),
        path: 'etat_de_lieux/42/signatures/locataire-1700.png',
      );
      expect(ref, 'doc:etat_de_lieux/42/signatures/u1/h.png');
      expect(fake.lastUploadUrlBody['folder'], 'etat_de_lieux/42/signatures');
      expect(StorageService.isSignatureRef(ref), isTrue);
    });

    test('dossier explicite prioritaire sur le chemin', () async {
      fake
        ..bucket = 'documents'
        ..path = 'coffre/u1/s.png';
      await StorageService.uploadDocument(
        bytes: _png(),
        path: 'peu importe/ici.png',
        folder: 'coffre',
      );
      expect(fake.lastUploadUrlBody['folder'], 'coffre');
    });
  });

  group('resolveUrl() sur pg', () {
    test('URL publique inchangée, aucun appel', () async {
      expect(await StorageService.resolveUrl('https://h/p/a.jpg'), 'https://h/p/a.jpg');
      expect(fake.calls, isEmpty);
    });

    test('photo d\'EDL → URL signée (600 s max), mise en cache sans 2e appel',
        () async {
      fake.route = (r) => r.url.path.startsWith('/storage/v1/object/sign/')
          ? _json({'signed_url': 'http://s3.test/documents/x?sig=1', 'expires_in': 600})
          : null;
      const ref = 'doc:etat_de_lieux/7/murs/u/cache-test.jpg';
      final a = await StorageService.resolveUrl(ref);
      final b = await StorageService.resolveUrl(ref);
      expect(a, 'http://s3.test/documents/x?sig=1');
      expect(b, a);
      expect(fake.calls.length, 1, reason: 'cache mémoire de l\'URL signée');
      expect(jsonDecode(fake.calls.single.body), {'expires_in': 600});
    });

    test('déconnexion : les URLs signées en mémoire sont oubliées (un autre '
        'compte sur le même navigateur ne les réutilise pas)', () async {
      fake.route = (r) => r.url.path.startsWith('/storage/v1/object/sign/')
          ? _json({'signed_url': 'http://s3.test/documents/y?sig=1', 'expires_in': 600})
          : null;
      const ref = 'doc:etat_de_lieux/7/murs/u/logout-test.jpg';
      await StorageService.resolveUrl(ref);
      StorageService.clearSessionCaches();
      await StorageService.resolveUrl(ref);
      expect(fake.calls.length, 2, reason: 'chaque compte re-demande au serveur');
    });

    test('signature et coffre : JAMAIS d\'URL (même courte) — exception locale',
        () async {
      for (final ref in [
        'doc:signatures/u/a.png',
        'doc:etat_de_lieux/3/signatures/u/a.png',
        'doc:coffre/u/a.pdf',
      ]) {
        await expectLater(
          StorageService.resolveUrl(ref),
          throwsA(isA<PgStorageException>()
              .having((e) => e.code, 'code', 'presign_not_allowed')),
          reason: ref,
        );
      }
      expect(fake.calls, isEmpty, reason: 'le serveur n\'est même pas appelé');
    });
  });

  group('downloadBytes() sur pg', () {
    test('privé → GET /object/documents avec la session', () async {
      fake.route = (r) => http.Response.bytes([1, 2, 3], 200);
      final b = await StorageService.downloadBytes('doc:coffre/u/a.pdf');
      expect(b, [1, 2, 3]);
      expect(fake.calls.single.url.path, '/storage/v1/object/documents/coffre/u/a.pdf');
    });

    test('403, 404, 500 et réseau coupé → null (jamais d\'exception)', () async {
      for (final st in [403, 404, 500]) {
        fake.route = (r) => _json({'code': 'x'}, st);
        expect(await StorageService.downloadBytes('doc:signatures/u/a.png'),
            isNull, reason: '$st');
      }
      PgStorageApi.debugOverride = PgStorageApi(
        baseUrl: _gw,
        anonKey: 'a',
        tokenProvider: () async => 't',
        client: MockClient((r) async => throw Exception('hors ligne')),
      );
      expect(await StorageService.downloadBytes('doc:signatures/u/a.png'), isNull);
    });

    test('photo publique → GET direct, sans jeton ; absente → null', () async {
      fake.route = (r) => r.url.path.endsWith('absente.jpg')
          ? http.Response('', 404)
          : http.Response.bytes([9], 200);
      expect(await StorageService.downloadBytes('$_gw/storage/v1/object/public/photos/a.jpg'), [9]);
      expect(fake.calls.single.headers.containsKey('Authorization'), isFalse);
      expect(await StorageService.downloadBytes('$_gw/storage/v1/object/public/photos/absente.jpg'), isNull);
    });
  });

  group('delete() sur pg', () {
    test('privé → DELETE /object/documents', () async {
      fake.route = (r) => _json([{'name': 'x'}]);
      await StorageService.delete('doc:etat_de_lieux/1/murs/u/a.jpg');
      final c = fake.calls.single;
      expect(c.method, 'DELETE');
      expect(c.url.path, '/storage/v1/object/documents');
      expect(jsonDecode(c.body), {'prefixes': ['etat_de_lieux/1/murs/u/a.jpg']});
    });

    test('photo publique → DELETE /object/photos avec le chemin extrait',
        () async {
      fake.route = (r) => _json([{'name': 'x'}]);
      await StorageService.delete('$_gw/storage/v1/object/public/photos/chambres/u/a%20b.jpg');
      final c = fake.calls.single;
      expect(c.url.path, '/storage/v1/object/photos');
      expect(jsonDecode(c.body), {'prefixes': ['chambres/u/a b.jpg']});
    });

    test('URL qui n\'est pas une photo de la base → sans effet', () async {
      await StorageService.delete('https://autre.example/img.jpg');
      expect(fake.calls, isEmpty);
    });
  });

  group('miniatures et Realtime', () {
    test('pas d\'imgproxy sur pg : l\'URL originale, jamais /render/image', () {
      const u = '$_gw/storage/v1/object/public/photos/chambres/u/a.jpg';
      for (final px in [100.0, 400.0, 1600.0]) {
        expect(StorageService.thumbnailUrl(u, px), u);
      }
    });

    test('o Realtime passa a existir em pg desde a E9b (fluxo SSE)', () {
      expect(RealtimeService.available, isTrue);
      expect(
        RealtimeService.transportFor(DbTarget.pg),
        RealtimeTransport.sse,
      );
    });
  });

  group('hors pg : le chemin Supabase est INCHANGÉ', () {
    test('local : l\'envoi passe par le client Supabase (non initialisé ici), '
        'jamais par le nouveau backend', () async {
      dotenv.loadFromString(envString: 'DB_TARGET=local');
      await expectLater(
        StorageService.upload(bytes: _png(), filename: 'a.png', folder: 'chambres'),
        throwsA(anything),
      );
      expect(fake.calls, isEmpty);
      await expectLater(
        StorageService.uploadDocument(bytes: _png(), path: 'coffre/u/a.png'),
        throwsA(anything),
      );
      expect(fake.calls, isEmpty);
    });

    test('cloud : une ref privée ne passe jamais par le backend pg',
        () async {
      dotenv.loadFromString(envString: 'DB_TARGET=cloud');
      // Aucun appel à l'API pg même pour une ref privée.
      expect(await StorageService.downloadBytes('doc:coffre/u/a.pdf'), isNull);
      expect(fake.calls, isEmpty);
    });
  });
}
