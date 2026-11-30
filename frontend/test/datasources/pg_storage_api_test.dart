import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Contrat REST des fichiers du nouveau backend (E8a, `BACKEND_SPRING.md` § 12.3)
/// vu du client : aucune dépendance à `Supabase.instance`, tout passe par un
/// `MockClient`. Les secrets ci-dessous sont des valeurs de test factices.
const _base = 'http://gw.test';
const _s3 = 'http://s3.test/incoming/ticket-path';

Uint8List _png() => Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4, //
    ]);
Uint8List _jpeg() => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
Uint8List _webp() => Uint8List.fromList(
      [...'RIFF'.codeUnits, 1, 0, 0, 0, ...'WEBP'.codeUnits, 9, 9],
    );
Uint8List _pdf() => Uint8List.fromList('%PDF-1.7 corps'.codeUnits);
Uint8List _gif() => Uint8List.fromList('GIF89a'.codeUnits + [1, 2, 3]);

http.Response _json(Object body, [int status = 200, Map<String, String>? h]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json', ...?h},
    );

Map<String, dynamic> _uploadUrlBody({
  String bucket = 'photos',
  String path = 'chambres/u1/abc.png',
}) => {
      'url': _s3,
      'headers': {
        'content-type': 'image/png',
        'cache-control': 'public, max-age=31536000, immutable',
      },
      'ticket': 'tk-1',
      'bucket': bucket,
      'path': path,
      'expires_in': 300,
    };

PgStorageApi _api(
  Future<http.Response> Function(http.Request) h, {
  Future<String?> Function()? refresh,
  String? token = 'tok-1',
}) => PgStorageApi(
      baseUrl: '$_base/',
      anonKey: 'anon-key',
      tokenProvider: () async => token,
      refreshToken: refresh,
      client: MockClient(h),
    );

void main() {
  group('upload en 2 étapes', () {
    test('upload-url → PUT direct avec EXACTEMENT les en-têtes rendus → commit',
        () async {
      final calls = <http.Request>[];
      final api = _api((r) async {
        calls.add(r);
        if (r.url.path == '/storage/v1/object/upload-url') {
          return _json(_uploadUrlBody());
        }
        if (r.method == 'PUT') return http.Response('', 200);
        if (r.url.path == '/storage/v1/object/commit') {
          return _json({
            'bucket': 'photos',
            'path': 'chambres/u1/abc.png',
            'public_path': '/storage/v1/object/public/photos/chambres/u1/abc.png',
          });
        }
        return http.Response('?', 500);
      });

      final bytes = _png();
      final r = await api.upload(
        folder: 'chambres',
        bytes: bytes,
        contentType: 'image/png',
      );

      expect(calls.map((c) => '${c.method} ${c.url}'), [
        'POST $_base/storage/v1/object/upload-url',
        'PUT $_s3',
        'POST $_base/storage/v1/object/commit',
      ]);
      // 1) upload-url : Bearer + corps JSON snake_case.
      expect(calls[0].headers['Authorization'], 'Bearer tok-1');
      expect(jsonDecode(calls[0].body), {
        'folder': 'chambres',
        'content_type': 'image/png',
        'size': bytes.length,
      });
      // 2) PUT : seulement les en-têtes signés ; JAMAIS Authorization/apikey ;
      // content-type sans « ; charset » (casserait la signature SigV4).
      final put = calls[1];
      expect(put.headers['content-type'], 'image/png');
      expect(put.headers['cache-control'], 'public, max-age=31536000, immutable');
      final putKeys = put.headers.keys.map((k) => k.toLowerCase()).toSet();
      expect(putKeys.contains('authorization'), isFalse);
      expect(putKeys.contains('apikey'), isFalse);
      expect(put.bodyBytes, bytes);
      // 3) commit : seulement le ticket.
      expect(jsonDecode(calls[2].body), {'ticket': 'tk-1'});
      expect(calls[2].headers['Authorization'], 'Bearer tok-1');

      expect(r.bucket, 'photos');
      expect(r.path, 'chambres/u1/abc.png');
      expect(r.publicPath,
          '/storage/v1/object/public/photos/chambres/u1/abc.png');
    });

    test('401 → un seul rafraîchissement du jeton puis une 2e tentative',
        () async {
      var n = 0;
      final tokens = <String?>[];
      final api = _api(
        (r) async {
          if (r.url.path.endsWith('/upload-url')) {
            tokens.add(r.headers['Authorization']);
            n++;
            return n == 1
                ? _json({'error': 'bad_jwt', 'code': 'bad_jwt'}, 401)
                : _json(_uploadUrlBody());
          }
          if (r.method == 'PUT') return http.Response('', 200);
          return _json({'bucket': 'photos', 'path': 'chambres/u1/abc.png'});
        },
        refresh: () async => 'tok-2',
      );
      await api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png');
      expect(tokens, ['Bearer tok-1', 'Bearer tok-2']);
    });

    test('401 persistant → erreur de session, pas de boucle', () async {
      var n = 0;
      final api = _api(
        (r) async {
          n++;
          return _json({'error': 'bad_jwt', 'code': 'bad_jwt'}, 401);
        },
        refresh: () async => 'tok-2',
      );
      await expectLater(
        api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>().having((e) => e.code, 'code', 'bad_jwt')),
      );
      expect(n, 2);
    });

    test('sans session → erreur de session, sans appeler le réseau', () async {
      var n = 0;
      final api = _api((r) async {
        n++;
        return http.Response('', 200);
      }, token: null);
      await expectLater(
        api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>()),
      );
      expect(n, 0);
    });

    test('PUT refusé → erreur, le commit n\'a pas lieu', () async {
      final seen = <String>[];
      final api = _api((r) async {
        seen.add(r.method);
        if (r.url.path.endsWith('/upload-url')) return _json(_uploadUrlBody());
        return http.Response('<Error/>', 403);
      });
      await expectLater(
        api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>()),
      );
      expect(seen, ['POST', 'PUT']);
    });

    test('erreurs du commit : invalid_upload (422) et upload_not_found (409)',
        () async {
      for (final (status, code, quoi) in [
        (422, 'invalid_upload', 'format'),
        (409, 'upload_not_found', 'abouti'),
      ]) {
        final api = _api((r) async {
          if (r.url.path.endsWith('/upload-url')) return _json(_uploadUrlBody());
          if (r.method == 'PUT') return http.Response('', 200);
          return _json({'error': code, 'code': code}, status);
        });
        await expectLater(
          api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
          throwsA(isA<PgStorageException>()
              .having((e) => e.code, 'code', code)
              .having((e) => e.message, 'message', contains(quoi))),
        );
      }
    });
  });

  group('validation côté client (aucun appel réseau)', () {
    Future<void> refuse(
      String folder,
      Uint8List bytes,
      String mime,
      Matcher msg,
    ) async {
      var n = 0;
      final api = _api((r) async {
        n++;
        return http.Response('', 500);
      });
      await expectLater(
        api.upload(folder: folder, bytes: bytes, contentType: mime),
        throwsA(isA<PgStorageException>().having((e) => e.message, 'message', msg)),
      );
      expect(n, 0, reason: 'rien ne doit partir pour un fichier refusé');
    }

    test('gif n\'est plus accepté (changement de contrat E8a)', () async {
      await refuse('chambres', _gif(), 'image/gif', contains('Format non accepté'));
    });
    test('signatures : PNG seulement, 2 Mo', () async {
      await refuse('signatures', _jpeg(), 'image/jpeg', contains('PNG'));
      await refuse('signatures', Uint8List(2 * 1024 * 1024 + 1), 'image/png',
          contains('2 Mo'));
    });
    test('photo publique : 20 Mo ; photo d\'EDL : 10 Mo', () async {
      await refuse('chambres', Uint8List(20 * 1024 * 1024 + 1), 'image/jpeg',
          contains('20 Mo'));
      await refuse('etat_de_lieux/12/murs', Uint8List(10 * 1024 * 1024 + 1),
          'image/jpeg', contains('10 Mo'));
    });
    test('coffre : PDF accepté, webp refusé, 10 485 760 octets max', () async {
      await refuse('coffre', _webp(), 'image/webp', contains('PDF'));
      await refuse('coffre', Uint8List(10485761), 'application/pdf',
          contains('10 Mo'));
    });
    test('fichier vide', () async {
      await refuse('chambres', Uint8List(0), 'image/png', contains('vide'));
    });

    test('PDF du coffre accepté (envoi complet)', () async {
      final seen = <String>[];
      final api = _api((r) async {
        seen.add('${r.method} ${r.url.path}');
        if (r.url.path.endsWith('/upload-url')) {
          expect(jsonDecode(r.body)['content_type'], 'application/pdf');
          return _json(_uploadUrlBody(bucket: 'documents', path: 'coffre/u1/a.pdf'));
        }
        if (r.method == 'PUT') return http.Response('', 200);
        return _json({'bucket': 'documents', 'path': 'coffre/u1/a.pdf'});
      });
      final r = await api.upload(
        folder: 'coffre',
        bytes: _pdf(),
        contentType: 'application/pdf',
      );
      expect(r.bucket, 'documents');
      expect(r.publicPath, isNull);
      expect(seen.length, 3);
    });
  });

  group('erreurs du serveur → messages français', () {
    Future<PgStorageException> erreur(
      int status,
      Map<String, Object?> body, {
      Map<String, String>? h,
    }) async {
      final api = _api((r) async => _json(body, status, h));
      try {
        await api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png');
      } on PgStorageException catch (e) {
        return e;
      }
      fail('aurait dû lever');
    }

    test('413 file_too_large avec max_bytes', () async {
      final e = await erreur(
          413, {'error': 'file_too_large', 'code': 'file_too_large', 'max_bytes': 10485760});
      expect(e.maxBytes, 10485760);
      expect(e.message, contains('10 Mo'));
    });
    test('415 file_type_not_allowed', () async {
      final e = await erreur(
          415, {'error': 'file_type_not_allowed', 'code': 'file_type_not_allowed'});
      expect(e.message, contains('Format non accepté'));
    });
    test('403 forbidden : phrase unique, sans détail du serveur', () async {
      final e = await erreur(403, {'error': 'forbidden', 'code': 'forbidden',
        'message': 'Accès refusé à ce fichier.'});
      expect(e.message, contains("droit d'accéder"));
    });
    test('429 avec Retry-After', () async {
      final e = await erreur(429,
          {'error': 'over_request_rate_limit', 'code': 'over_request_rate_limit'},
          h: {'retry-after': '17'});
      expect(e.retryAfterSeconds, 17);
      expect(e.message, contains('17 s'));
    });
    test('503 storage_unavailable : indisponible, plus « bientôt »', () async {
      final e = await erreur(503, {'error': 'storage_unavailable', 'code': 'storage_unavailable'});
      expect(e.message, contains('momentanément indisponible'));
      expect(e.message, isNot(contains('bientôt')));
    });
    test('corps non JSON (proxy) : message générique, jamais le HTML brut',
        () async {
      final api = _api((r) async => http.Response('<html>502 Bad Gateway</html>', 502));
      await expectLater(
        api.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>()
            .having((e) => e.message, 'message', isNot(contains('<html>')))),
      );
    });
    test('réseau coupé → « Connexion impossible » ; délai → idem', () async {
      final off = _api((r) async => throw const FormatException('boom'));
      await expectLater(
        off.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>()
            .having((e) => e.code, 'code', 'network')
            .having((e) => e.message, 'message', contains('Connexion impossible'))),
      );
      final slow = PgStorageApi(
        baseUrl: _base,
        anonKey: 'k',
        tokenProvider: () async => 't',
        timeout: const Duration(milliseconds: 20),
        client: MockClient((r) => Completer<http.Response>().future),
      );
      await expectLater(
        slow.upload(folder: 'chambres', bytes: _png(), contentType: 'image/png'),
        throwsA(isA<PgStorageException>().having((e) => e.code, 'code', 'network')),
      );
    });
    test('toString = la phrase française (jamais un nom de classe)', () async {
      final e = await erreur(503, {'code': 'storage_unavailable'});
      expect(e.toString(), e.message);
    });
  });

  group('URL signée, lecture, suppression', () {
    test('sign : expires_in borné, rend url + durée', () async {
      http.Request? seen;
      final api = _api((r) async {
        seen = r;
        return _json({'signed_url': 'http://s3.test/documents/x?sig=1', 'expires_in': 600});
      });
      final s = await api.signedUrl('etat_de_lieux/5/murs/u/a.jpg', seconds: 9999);
      expect(seen!.url.path, '/storage/v1/object/sign/documents/etat_de_lieux/5/murs/u/a.jpg');
      expect(jsonDecode(seen!.body), {'expires_in': 600}); // plafond du serveur
      expect(s.url, 'http://s3.test/documents/x?sig=1');
      expect(s.expiresIn, 600);
    });

    test('sign : 400 presign_not_allowed remonte (signature/coffre)', () async {
      final api = _api((r) async =>
          _json({'error': 'presign_not_allowed', 'code': 'presign_not_allowed'}, 400));
      await expectLater(
        api.signedUrl('signatures/u/a.png'),
        throwsA(isA<PgStorageException>()
            .having((e) => e.code, 'code', 'presign_not_allowed')),
      );
    });

    test('downloadPrivate : Bearer, octets ; 403/404 → null ; 500 → exception',
        () async {
      final body = Uint8List.fromList([9, 8, 7]);
      http.Request? seen;
      final ok = _api((r) async {
        seen = r;
        return http.Response.bytes(body, 200);
      });
      expect(await ok.downloadPrivate('coffre/u/a.pdf'), body);
      expect(seen!.method, 'GET');
      expect(seen!.url.path, '/storage/v1/object/documents/coffre/u/a.pdf');
      expect(seen!.headers['Authorization'], 'Bearer tok-1');

      for (final code in [403, 404]) {
        final api = _api((r) async => _json({'code': 'forbidden'}, code));
        expect(await api.downloadPrivate('coffre/u/a.pdf'), isNull, reason: '$code');
      }
      final ko = _api((r) async => http.Response('x', 500));
      await expectLater(ko.downloadPrivate('a/b'), throwsA(isA<PgStorageException>()));
    });

    test('downloadPrivate encode chaque segment du chemin', () async {
      http.Request? seen;
      final api = _api((r) async {
        seen = r;
        return http.Response.bytes([1], 200);
      });
      await api.downloadPrivate('coffre/u1/mon fichier.pdf');
      expect(seen!.url.toString(), contains('mon%20fichier.pdf'));
    });

    test('fetchPublic : 200 → octets, 404 → null, sans en-tête d\'autorisation',
        () async {
      http.Request? seen;
      final api = _api((r) async {
        seen = r;
        return r.url.path.endsWith('missing.jpg')
            ? http.Response('', 404)
            : http.Response.bytes([1, 2], 200);
      });
      expect(await api.fetchPublic(Uri.parse('$_base/p/a.jpg')), [1, 2]);
      expect(seen!.headers.containsKey('Authorization'), isFalse);
      expect(await api.fetchPublic(Uri.parse('$_base/p/missing.jpg')), isNull);
    });

    test('remove : DELETE /object/<bucket> avec prefixes ; liste vide = rien',
        () async {
      http.Request? seen;
      final api = _api((r) async {
        seen = r;
        return _json([{'name': 'a/b.jpg'}]);
      });
      await api.remove('photos', ['a/b.jpg']);
      expect(seen!.method, 'DELETE');
      expect(seen!.url.path, '/storage/v1/object/photos');
      expect(jsonDecode(seen!.body), {'prefixes': ['a/b.jpg']});

      seen = null;
      await api.remove('photos', []);
      expect(seen, isNull);
    });

    test('remove : 403 lève (le dépôt d\'un autre n\'est pas supprimable)',
        () async {
      final api = _api((r) async => _json({'code': 'forbidden'}, 403));
      await expectLater(api.remove('documents', ['x/y']), throwsA(isA<PgStorageException>()));
    });
  });

  group('règles pures', () {
    test('sniff : jpeg, png, webp, pdf ; gif et inconnu → null', () {
      expect(PgStorageRules.sniffMime(_jpeg()), 'image/jpeg');
      expect(PgStorageRules.sniffMime(_png()), 'image/png');
      expect(PgStorageRules.sniffMime(_webp()), 'image/webp');
      expect(PgStorageRules.sniffMime(_pdf()), 'application/pdf');
      expect(PgStorageRules.sniffMime(_gif()), isNull);
      expect(PgStorageRules.sniffMime(Uint8List(0)), isNull);
      expect(PgStorageRules.sniffMime([0xFF, 0xD8]), isNull);
    });

    test('bucket et dossier d\'un chemin privé', () {
      expect(PgStorageRules.bucketForFolder('chambres'), 'photos');
      expect(PgStorageRules.bucketForFolder('photos'), 'photos');
      expect(PgStorageRules.bucketForFolder('signatures'), 'documents');
      expect(PgStorageRules.bucketForFolder('coffre'), 'documents');
      expect(PgStorageRules.bucketForFolder('etat_de_lieux/3/murs'), 'documents');

      expect(PgStorageRules.folderOfPath('coffre/u1/17.pdf'), 'coffre');
      expect(PgStorageRules.folderOfPath('signatures/u1/17.png'), 'signatures');
      expect(
        PgStorageRules.folderOfPath('etat_de_lieux/42/signatures/locataire-17.png'),
        'etat_de_lieux/42/signatures',
      );
      expect(PgStorageRules.folderOfPath('chambres/u1/17.jpg'), 'chambres');
    });

    test('limites par zone', () {
      expect(PgStorageRules.maxBytesFor('chambres'), 20 * 1024 * 1024);
      expect(PgStorageRules.maxBytesFor('etat_de_lieux/1/murs'), 10 * 1024 * 1024);
      expect(PgStorageRules.maxBytesFor('etat_de_lieux/1/signatures'), 2 * 1024 * 1024);
      expect(PgStorageRules.maxBytesFor('signatures'), 2 * 1024 * 1024);
      expect(PgStorageRules.maxBytesFor('coffre'), 10485760);
    });
  });
}
