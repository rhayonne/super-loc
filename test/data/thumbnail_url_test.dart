import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/thumbnail_url.dart';

void main() {
  const base = 'http://127.0.0.1:54321';
  const photo = '$base/storage/v1/object/public/photos/immeubles/u1/1.jpg';

  String thumb(String url,
          {double px = 400, String supa = base, bool enabled = true}) =>
      thumbnailUrlFor(url, targetPx: px, supabaseUrl: supa, enabled: enabled);

  group('thumbnailWidthFor', () {
    test('arrondit vers le haut à une largeur servie', () {
      expect(thumbnailWidthFor(1), 200);
      expect(thumbnailWidthFor(200), 200);
      expect(thumbnailWidthFor(201), 400);
      expect(thumbnailWidthFor(780), 800);
      expect(thumbnailWidthFor(1600), 1600);
    });
    test('au-delà de la plus grande largeur → original (null)', () {
      expect(thumbnailWidthFor(1601), isNull);
    });
    test('valeur absurde → plus petite largeur', () {
      expect(thumbnailWidthFor(0), 200);
      expect(thumbnailWidthFor(double.nan), 200);
    });
  });

  group('thumbnailUrlFor', () {
    test('photo publique de la base courante → route render', () {
      expect(
        thumb(photo, px: 700),
        '$base/storage/v1/render/image/public/photos/immeubles/u1/1.jpg'
        '?width=800&quality=$kThumbnailQuality',
      );
    });

    test('tolère un slash final sur l’URL Supabase', () {
      expect(thumb(photo, supa: '$base/'), contains('/render/image/public/'));
    });

    test('désactivé (cloud Free) → original', () {
      expect(thumb(photo, enabled: false), photo);
    });

    test('autre hôte → original (ne réécrit jamais une URL étrangère)', () {
      expect(thumb(photo, supa: 'https://autre.supabase.co'), photo);
      const ext = 'https://images.example.com/a.jpg';
      expect(thumb(ext), ext);
    });

    test('hors du bucket public photos → original', () {
      const docs = '$base/storage/v1/object/public/documents/x.png';
      expect(thumb(docs), docs);
      expect(thumb('doc:signatures/u1/1.png'), 'doc:signatures/u1/1.png');
    });

    test('URL déjà paramétrée ou vide → inchangée', () {
      expect(thumb('$photo?t=1'), '$photo?t=1');
      expect(thumb(''), '');
    });

    test('besoin plus grand que 1600 px → original', () {
      expect(thumb(photo, px: 2400), photo);
    });
  });
}
