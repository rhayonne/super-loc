import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/address_search.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';

AddressSuggestion _s(
  String label, {
  String city = 'Caen',
  String postcode = '14000',
}) => AddressSuggestion(
  label: label,
  city: city,
  postcode: postcode,
  department: 'Calvados',
  region: 'Normandie',
  latitude: 49.18,
  longitude: -0.37,
);

void main() {
  group('AddressSearchService.buildUri', () {
    test('requête large : limit=6, autocomplete=1, pas de type', () {
      final u = AddressSearchService.buildUri('rue Saint-Pierre Caen');
      expect(u.host, 'data.geopf.fr');
      expect(u.path, '/geocodage/search/');
      expect(u.queryParameters['q'], 'rue Saint-Pierre Caen');
      expect(u.queryParameters['limit'], '6');
      expect(u.queryParameters['autocomplete'], '1');
      expect(u.queryParameters.containsKey('type'), isFalse);
    });

    test('requête housenumber : même base + type=housenumber', () {
      final u = AddressSearchService.buildUri(
        ' 24 rue Saint-Pierre 14000 Caen ',
        housenumber: true,
      );
      expect(u.queryParameters['q'], '24 rue Saint-Pierre 14000 Caen');
      expect(u.queryParameters['type'], 'housenumber');
      expect(u.queryParameters['limit'], '6');
      expect(u.queryParameters['autocomplete'], '1');
    });
  });

  group('AddressSearchService.startsWithHouseNumber', () {
    test('code postal tapé : filtre postcode ajouté ; sinon absent', () {
      final avec = AddressSearchService.buildUri('24 rue saint pierre 14000');
      expect(avec.queryParameters['postcode'], '14000');
      final sans = AddressSearchService.buildUri('24 rue saint pierre caen');
      expect(sans.queryParameters.containsKey('postcode'), isFalse);
      expect(AddressSearchService.postcodeIn('123456'), isNull);
    });

    test('numéro de voie en tête', () {
      expect(AddressSearchService.startsWithHouseNumber('24 rue X'), isTrue);
      expect(AddressSearchService.startsWithHouseNumber('12 bis rue X'), isTrue);
    });
    test('pas de numéro / code postal / numéro seul', () {
      expect(AddressSearchService.startsWithHouseNumber('rue X 14000'), isFalse);
      expect(AddressSearchService.startsWithHouseNumber('14000 Caen'), isFalse);
      expect(AddressSearchService.startsWithHouseNumber('24'), isFalse);
    });
  });

  group('AddressSearchService.searchWith (stratégie, sans réseau)', () {
    test('saisie sans numéro : une seule requête, large', () async {
      final calls = <Uri>[];
      final res = await AddressSearchService.searchWith('rue Saint-Pierre Caen',
          (u) async {
        calls.add(u);
        return [_s('Rue Saint-Pierre 14000 Caen')];
      });
      expect(calls, hasLength(1));
      expect(calls.single.queryParameters.containsKey('type'), isFalse);
      expect(res.single.label, 'Rue Saint-Pierre 14000 Caen');
    });

    test('numéro connu de la BAN : housenumber d\'abord, résultat précis',
        () async {
      final calls = <Uri>[];
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async {
          calls.add(u);
          return [_s('24 Rue Saint-Pierre 14000 Caen')];
        },
      );
      expect(calls, hasLength(1));
      expect(calls.single.queryParameters['type'], 'housenumber');
      expect(res.single.label, '24 Rue Saint-Pierre 14000 Caen');
    });

    test('numéro inconnu : retombe sur la recherche large', () async {
      final calls = <Uri>[];
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async {
          calls.add(u);
          if (u.queryParameters['type'] == 'housenumber') return const [];
          return [_s('Rue Saint-Pierre 14000 Caen')];
        },
      );
      expect(calls, hasLength(2));
      expect(calls[0].queryParameters['type'], 'housenumber');
      expect(calls[1].queryParameters.containsKey('type'), isFalse);
      expect(res.single.label, 'Rue Saint-Pierre 14000 Caen');
    });

    test('housenumber rend un AUTRE numéro (22 pour 24) : on l\'écarte',
        () async {
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async {
          if (u.queryParameters['type'] == 'housenumber') {
            return [_s('22 Rue Saint-Pierre 14000 Caen')];
          }
          return [_s('Rue Saint-Pierre 14000 Caen')];
        },
      );
      expect(res.single.label, 'Rue Saint-Pierre 14000 Caen');
    });

    test('échec réseau sur housenumber : pas d\'exception, repli large',
        () async {
      var n = 0;
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async {
          if (n++ == 0) throw Exception('réseau');
          return [_s('Rue Saint-Pierre 14000 Caen')];
        },
      );
      expect(res, hasLength(1));
    });

    test('moins de 3 caractères : aucune requête', () async {
      var called = false;
      final res = await AddressSearchService.searchWith('24', (u) async {
        called = true;
        return const [];
      });
      expect(res, isEmpty);
      expect(called, isFalse);
    });
  });

  // Réponses réelles de data.geopf.fr (29/11/2026) pour « 24 rue Saint-Pierre
  // 14000 Caen » : aucun 24 rue Saint-Pierre n'existe dans la BAN pour Caen.
  group('numéro inconnu : la BAN rend des rues AUTRES portant le même numéro',
      () {
    final housenumberNoise = [
      _s('24 Rue Pierre Girard 14000 Caen'),
      _s('24 Rue Pierre Gringoire 14000 Caen'),
      _s('24 Rue Isidore Pierre 14000 Caen'),
      _s('24 Route de Caen 14170 Saint-Pierre-en-Auge',
          city: 'Saint-Pierre-en-Auge', postcode: '14170'),
    ];
    final wide = [
      _s('Rue Saint-Pierre 14000 Caen'),
      _s('Place Saint-Pierre 14000 Caen'),
      ...housenumberNoise.take(2),
    ];

    test('REPRO : la rue est proposée, pas les 24 d\'autres rues', () async {
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async =>
            u.queryParameters['type'] == 'housenumber' ? housenumberNoise : wide,
      );
      expect(res.map((s) => s.label), contains('Rue Saint-Pierre 14000 Caen'));
      expect(res.map((s) => s.label), isNot(contains('24 Rue Pierre Girard 14000 Caen')));
      expect(res.map((s) => s.label).where((l) => l.startsWith('24 ')), isEmpty);
    });

    test('sans code postal tapé (« … Caen »), même résultat', () async {
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre Caen',
        (u) async =>
            u.queryParameters['type'] == 'housenumber' ? housenumberNoise : wide,
      );
      expect(res.first.label, 'Rue Saint-Pierre 14000 Caen');
    });

    test('la recherche large ne rend que du bruit numéroté : rue seule',
        () async {
      final calls = <Uri>[];
      final res = await AddressSearchService.searchWith(
        '24 rue Saint-Pierre 14000 Caen',
        (u) async {
          calls.add(u);
          if (u.queryParameters['type'] == 'housenumber') return housenumberNoise;
          if (u.queryParameters['q']!.startsWith('24')) return housenumberNoise;
          return [_s('Rue Saint-Pierre 14000 Caen')];
        },
      );
      expect(calls.last.queryParameters['q'], 'rue Saint-Pierre 14000 Caen');
      expect(res.single.label, 'Rue Saint-Pierre 14000 Caen');
    });

    test('numéro EXISTANT sur la bonne rue : adresse précise gardée', () async {
      final res = await AddressSearchService.searchWith(
        '22 rue Saint-Pierre Caen',
        (u) async => [
          _s('22 Rue Saint-Pierre 14000 Caen'),
          _s('22 Rue Pierre Anne 14000 Caen'),
        ],
      );
      expect(res.map((s) => s.label), ['22 Rue Saint-Pierre 14000 Caen']);
    });
  });

  group('AddressSearchService.streetMatches', () {
    test('tiret / espace, accents, casse, mot de liaison', () {
      expect(
        AddressSearchService.streetMatches(
            '5 rue saint pierre', _s('5 Rue Saint-Pierre 14000 Caen')),
        isTrue,
      );
      expect(
        AddressSearchService.streetMatches(
            '3 rue de la Paix 75002 Paris',
            _s('3 Rue de la Paix 75002 Paris', city: 'Paris', postcode: '75002')),
        isTrue,
      );
      expect(
        AddressSearchService.streetMatches('8 rue evreux', _s('8 Rue d\'Évreux 14000 Caen')),
        isTrue,
      );
    });
    test('saisie en cours : le dernier mot peut être un début', () {
      expect(
        AddressSearchService.streetMatches(
            '24 rue saint pie', _s('24 Rue Saint-Pierre 14000 Caen')),
        isTrue,
      );
      expect(
        AddressSearchService.streetMatches(
            '24 rue saint pie', _s('24 Rue Pierre Girard 14000 Caen')),
        isFalse,
      );
    });
    test('abréviation de voie et ville tapée', () {
      expect(
        AddressSearchService.streetMatches(
            '12 av de la gare caen', _s('12 Avenue de la Gare 14000 Caen')),
        isTrue,
      );
    });
    test('« bis » n\'est pas confondu avec la voie', () {
      expect(
        AddressSearchService.streetMatches(
            '12 bis rue Saint-Pierre', _s('12 bis Rue Saint-Pierre 14000 Caen')),
        isTrue,
      );
    });
    test('rue différente → faux', () {
      expect(
        AddressSearchService.streetMatches(
            '24 rue Saint-Pierre', _s('24 Rue Isidore Pierre 14000 Caen')),
        isFalse,
      );
    });
  });
}
