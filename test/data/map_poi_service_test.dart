import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/map_poi_service.dart';
import 'package:habitafrance/data/models/map_poi.dart';

void main() {
  group('MapPoiService.buildQuery', () {
    test(
      'une seule catégorie → un seul jeu nommé et un seul `out`',
      () {
        final q = MapPoiService.buildQuery(
          bbox: '48.8,2.3,48.9,2.4',
          categories: {MapPoiCategory.transport},
        );
        expect(q, contains('->.c0;'));
        expect('.c0 out'.allMatches(q).length, 1);
        expect(q, isNot(contains('->.c1;')));
      },
    );

    test(
      'plusieurs catégories → un jeu nommé ET un `out` PAR catégorie '
      '(jamais un `out` partagé — voir la doc de `MapPoiService.fetch`)',
      () {
        final q = MapPoiService.buildQuery(
          bbox: '48.8,2.3,48.9,2.4',
          categories: {MapPoiCategory.pointInteret, MapPoiCategory.transport},
        );
        // Deux jeux de résultats distincts…
        expect(q, contains('->.c0;'));
        expect(q, contains('->.c1;'));
        // … et DEUX instructions `out`, une par jeu : une catégorie abondante
        // (points d'intérêt) ne doit jamais pouvoir épuiser à elle seule le
        // quota d'une autre catégorie moins fréquente (transport) via un
        // plafond global partagé.
        expect(q, contains('.c0 out center 120;'));
        expect(q, contains('.c1 out center 120;'));
        expect('out center 120'.allMatches(q).length, 2);
      },
    );

    test('la bbox est appliquée à chaque catégorie', () {
      const bbox = '48.8,2.3,48.9,2.4';
      final q = MapPoiService.buildQuery(
        bbox: bbox,
        categories: {MapPoiCategory.supermarche, MapPoiCategory.velo},
      );
      expect(q, contains('node["shop"="supermarket"]($bbox);'));
      expect(q, contains('node["amenity"="bicycle_rental"]($bbox);'));
    });
  });
}
