import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:image/image.dart' as img;

/// Teste des helpers purs de StorageService (sans accès réseau/Supabase) :
/// distinction référence privée (`doc:`) vs URL publique, et extraction de
/// chemin. Ces helpers pilotent l'affichage (PrivateImage) et la résolution
/// d'URL signée pour le bucket privé `documents`.
void main() {
  group('StorageService.isSignatureRef — signatures jamais en cache', () {
    test('signature enregistrée de l’utilisateur', () {
      expect(StorageService.isSignatureRef('doc:signatures/u1/1.png'), isTrue);
    });
    test('copie d’une signature dans un EDL', () {
      expect(
        StorageService.isSignatureRef(
            'doc:etat_de_lieux/42/signatures/locataire-1.png'),
        isTrue,
      );
    });
    test('photo d’EDL / observation → pas une signature', () {
      expect(
        StorageService.isSignatureRef('doc:etat_de_lieux/42/observations/u1/1.jpg'),
        isFalse,
      );
      expect(StorageService.isSignatureRef('doc:etat_de_lieux/signatures'),
          isFalse);
    });
    test('URL publique → jamais une signature', () {
      expect(
        StorageService.isSignatureRef(
            'https://x.supabase.co/storage/v1/object/public/photos/signatures/a.png'),
        isFalse,
      );
    });
  });

  group('StorageService — compression photo', () {
    // Une couleur unie se compresse à presque rien en JPEG — on ajoute du
    // bruit pour simuler le niveau de détail d'une vraie photo (sinon le
    // test ne déclencherait jamais le seuil de compression).
    Uint8List fakePhoto({int width = 3200, int height = 2400}) {
      var image = img.Image(width: width, height: height);
      image = img.noise(image, 80);
      return Uint8List.fromList(img.encodeJpg(image, quality: 100));
    }

    test('réduit une photo au-dessus de la cible sous la limite', () {
      final original = fakePhoto();
      expect(original.length, greaterThan(4 * 1024 * 1024));

      final compressed = compressPhotoForTest(original, maxDimension: 2000);

      expect(compressed.length, lessThanOrEqualTo(4 * 1024 * 1024));
      final decoded = img.decodeImage(compressed);
      expect(decoded, isNotNull);
      expect(decoded!.width <= 2000 || decoded.height <= 2000, isTrue);
    });

    test('redimensionne au plus grand côté demandé en préservant le ratio', () {
      final original = fakePhoto(width: 4800, height: 3600);
      final compressed = compressPhotoForTest(original, maxDimension: 1200);

      final decoded = img.decodeImage(compressed)!;
      expect(decoded.width, 1200);
      expect(decoded.height, 900);
    });

    test('renvoie les octets tels quels si le format est illisible', () {
      final garbage = Uint8List.fromList([1, 2, 3, 4, 5]);
      expect(compressPhotoForTest(garbage), garbage);
    });
  });


  group('StorageService — références', () {
    test('isPrivateRef : true pour une référence doc:', () {
      expect(
        StorageService.isPrivateRef('doc:etat_de_lieux/42/murs/uid/1.png'),
        isTrue,
      );
      expect(StorageService.isPrivateRef('doc:signatures/uid/1.png'), isTrue);
    });

    test('isPrivateRef : false pour une URL publique / héritée', () {
      expect(
        StorageService.isPrivateRef(
          'https://x.supabase.co/storage/v1/object/public/photos/chambres/uid/1.png',
        ),
        isFalse,
      );
      expect(StorageService.isPrivateRef(''), isFalse);
    });

    test('pathOfRef : retire le préfixe doc: pour une référence privée', () {
      expect(
        StorageService.pathOfRef('doc:etat_de_lieux/42/murs/uid/1.png'),
        'etat_de_lieux/42/murs/uid/1.png',
      );
    });

    test('pathOfRef : renvoie la valeur telle quelle pour une URL publique', () {
      const url =
          'https://x.supabase.co/storage/v1/object/public/photos/chambres/uid/1.png';
      expect(StorageService.pathOfRef(url), url);
    });

    test('docPrefix est cohérent avec isPrivateRef/pathOfRef', () {
      const path = 'etat_de_lieux/7/general/uid/2.png';
      final ref = '${StorageService.docPrefix}$path';
      expect(StorageService.isPrivateRef(ref), isTrue);
      expect(StorageService.pathOfRef(ref), path);
    });
  });
}
