import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/map_poi.dart';

void main() {
  group('MapPoiCategory.queryFor', () {
    test('applique la bbox à chaque motif, séparés par ;', () {
      const bbox = '48.8,2.3,48.9,2.4';
      final q = MapPoiCategory.supermarche.queryFor(bbox);
      expect(q, 'node["shop"="supermarket"]($bbox);');
    });

    test('une catégorie à plusieurs motifs applique la bbox à chacun', () {
      const bbox = '48.8,2.3,48.9,2.4';
      final q = MapPoiCategory.transport.queryFor(bbox);
      // Chaque motif séparé par `;` dans `overpassTag` doit se retrouver
      // borné individuellement — sinon Overpass ne comprendrait pas la
      // requête composée.
      expect(q, contains('node["highway"="bus_stop"]($bbox);'));
      expect(q, contains('node["amenity"="bus_station"]($bbox);'));
      expect(
        q,
        contains('node["railway"~"^(station|halt|tram_stop)\$"]($bbox);'),
      );
      expect(q, contains('node["station"="subway"]($bbox);'));
    });

    test('les 4 catégories ont un libellé et une couleur distincts', () {
      final colors = MapPoiCategory.values.map((c) => c.color).toSet();
      final labels = MapPoiCategory.values.map((c) => c.label).toSet();
      expect(colors.length, MapPoiCategory.values.length);
      expect(labels.length, MapPoiCategory.values.length);
    });
  });
}
