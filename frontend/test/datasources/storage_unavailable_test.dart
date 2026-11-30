import 'dart:typed_data';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Cible `pg` : le Storage (E8) et le Realtime (E9) n'existent pas encore.
/// Doit échouer proprement (message FR), jamais lever une erreur technique ni
/// toucher `Supabase.instance` (non initialisé ici : y toucher ferait échouer).
void main() {
  setUp(() => dotenv.loadFromString(envString: 'DB_TARGET=pg'));

  const msg = 'Les photos et documents seront disponibles bientôt';

  group('StorageService sur pg', () {
    test('upload → StorageUnavailableException avec le message FR', () async {
      await expectLater(
        StorageService.upload(
          bytes: Uint8List.fromList([1, 2, 3]),
          filename: 'a.jpg',
          folder: 'immeubles',
        ),
        throwsA(
          isA<StorageUnavailableException>().having(
            (e) => e.message,
            'message',
            contains(msg),
          ),
        ),
      );
    });

    test('uploadDocument (signature d\'EDL) idem', () async {
      await expectLater(
        StorageService.uploadDocument(bytes: Uint8List(1), path: 'x/y.png'),
        throwsA(isA<StorageUnavailableException>()),
      );
    });

    test('resolveUrl : URL publique inchangée ; fichier privé → indisponible',
        () async {
      expect(
        await StorageService.resolveUrl('https://h/photos/a.jpg'),
        'https://h/photos/a.jpg',
      );
      await expectLater(
        StorageService.resolveUrl('doc:etat_de_lieux/1/a.jpg'),
        throwsA(isA<StorageUnavailableException>()),
      );
    });

    test('downloadBytes d\'un fichier privé → null (jamais d\'exception)',
        () async {
      expect(await StorageService.downloadBytes('doc:signatures/u/a.png'), isNull);
    });

    test('delete : sans effet (rien à supprimer, pas de crash)', () async {
      await StorageService.delete('doc:etat_de_lieux/1/a.jpg');
      await StorageService.delete('https://h/photos/a.jpg');
    });

    test('hors pg le Storage reste disponible', () {
      dotenv.loadFromString(envString: 'DB_TARGET=local');
      expect(() => StorageService.assertAvailable(), returnsNormally);
    });
  });

  test('toString() = seulement a frase francesa (nunca o nome da classe)', () {
    expect(const StorageUnavailableException().toString(), msg);
    expect(const StorageUnavailableException().toString(), isNot(contains('Exception')));
  });

  group('userMessage', () {
    test('StorageUnavailableException → phrase dédiée, sans jargon', () {
      expect(userMessage(const StorageUnavailableException()), msg);
    });
  });

  group('RealtimeService sur pg', () {
    test('start() ne s\'abonne à rien (pas de Realtime, E9)', () {
      // Sans garde, `start()` toucherait Supabase.instance (non initialisé ici).
      expect(RealtimeService.available, isFalse);
    });
  });
}
