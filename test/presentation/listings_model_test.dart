import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';

ChambreModel _chambre({
  required int id,
  String nom = 'Chambre',
  String? immeuble = 'Résidence',
  String? ville = 'Caen',
  String? cp = '14000',
  String? departement = 'Calvados',
  String? region = 'Normandie',
  double? lat = 49.17,
  double? lon = -0.35,
  double? prix = 500,
  double? m2 = 12,
  bool meuble = true,
}) => ChambreModel(
  id: id,
  immeubleId: 1,
  roomName: nom,
  m2: m2,
  prixLoyer: prix,
  immeubleName: immeuble,
  immeubleCity: ville,
  immeubleCodePostal: cp,
  immeubleDepartment: departement,
  immeubleRegion: region,
  immeubleLatitude: lat,
  immeubleLongitude: lon,
  immeubleBailIndividuel: true,
  immeubleLocationMeuble: meuble,
);

ImmeublesModel _immeuble({
  required int id,
  String nom = 'Immeuble',
  String? ville = 'Lyon',
  double? lat = 45.75,
  double? lon = 4.85,
}) => ImmeublesModel(
  id: id,
  name: nom,
  city: ville,
  latitude: lat,
  longitude: lon,
  bailLocation: true,
);

ListingsData _data({
  List<ChambreModel> chambres = const [],
  List<ImmeublesModel> immeubles = const [],
}) => ListingsData(
  chambres: chambres,
  immeubles: immeubles,
  chargesMap: const {},
  equipMap: const {},
  dispoMap: const {},
  immeubleEquip: const {},
);

void main() {
  group('selectListings — la liste et la carte voient la même chose', () {
    test('mélange chambres (colocation) et immeubles (location)', () {
      final items = selectListings(
        data: _data(
          chambres: [_chambre(id: 1)],
          immeubles: [_immeuble(id: 2)],
        ),
        filter: ChambreFilter.empty,
      );
      expect(items.whereType<ChambreListing>(), hasLength(1));
      expect(items.whereType<ImmeubleListing>(), hasLength(1));
    });

    test('les bascules de catégorie retirent bien une catégorie entière', () {
      final data = _data(
        chambres: [_chambre(id: 1)],
        immeubles: [_immeuble(id: 2)],
      );
      expect(
        selectListings(
          data: data,
          filter: ChambreFilter.empty,
          showLocation: false,
        ).whereType<ImmeubleListing>(),
        isEmpty,
      );
      expect(
        selectListings(
          data: data,
          filter: ChambreFilter.empty,
          showColocation: false,
        ).whereType<ChambreListing>(),
        isEmpty,
      );
    });

    test('un filtre de prix s’applique — c’est ce qui vaudra sur la carte', () {
      // La carte reçoit le résultat de cette même fonction : si le filtre
      // marche ici, il marche là-bas. C'est tout l'intérêt de l'avoir sortie
      // des widgets.
      final data = _data(
        chambres: [
          _chambre(id: 1, prix: 400),
          _chambre(id: 2, prix: 900),
        ],
      );
      final items = selectListings(
        data: data,
        filter: const ChambreFilter(prixMax: 500),
      );
      expect(items, hasLength(1));
      expect((items.first as ChambreListing).chambre.id, 1);
    });

    test('filtre ville + filtre meublé se cumulent', () {
      final data = _data(
        chambres: [
          _chambre(id: 1, ville: 'Caen', meuble: true),
          _chambre(id: 2, ville: 'Caen', meuble: false),
          _chambre(id: 3, ville: 'Lyon', meuble: true),
        ],
      );
      final items = selectListings(
        data: data,
        filter: const ChambreFilter(city: 'Caen', meuble: true),
      );
      expect(items, hasLength(1));
      expect((items.first as ChambreListing).chambre.id, 1);
    });

    test('tri alphabétique stable, toutes catégories confondues', () {
      final items = selectListings(
        data: _data(
          chambres: [_chambre(id: 1, immeuble: 'Zèbre')],
          immeubles: [_immeuble(id: 2, nom: 'Alpha')],
        ),
        filter: ChambreFilter.empty,
      );
      expect(items.map((i) => i.sortKey), ['alpha', 'zèbre']);
    });
  });

  group('disponibilité — portée par l’annonce jusqu’à la carte', () {
    test('selectListings pose la disponibilité de chaque chambre', () {
      final dispo = ChambreDisponibiliteModel(
        chambreId: 1,
        disponible: false,
        dateDisponible: DateTime(2027, 11, 30),
      );
      final items = selectListings(
        data: ListingsData(
          chambres: [_chambre(id: 1), _chambre(id: 2)],
          immeubles: const [],
          chargesMap: const {},
          equipMap: const {},
          dispoMap: {1: dispo},
          immeubleEquip: const {},
        ),
        filter: ChambreFilter.empty,
      ).cast<ChambreListing>();
      expect(items.firstWhere((i) => i.chambre.id == 1).disponibilite, dispo);
      expect(
        items.firstWhere((i) => i.chambre.id == 2).disponibilite,
        isNull,
      );
    });
  });

  group('position — ce qui est plaçable sur la carte', () {
    test('une chambre prend les coordonnées de son immeuble', () {
      final item = ChambreListing(_chambre(id: 1, lat: 49.1, lon: -0.3));
      expect(item.position?.lat, 49.1);
      expect(item.position?.lon, -0.3);
    });

    test('sans coordonnées, l’annonce existe mais n’est pas plaçable', () {
      // Cas réel : un immeuble saisi avant la carte, ou une adresse que la BAN
      // ne sait pas géocoder. Il doit rester dans la liste — d'où `position`
      // nul plutôt qu'une exclusion en amont.
      final item = ChambreListing(_chambre(id: 1, lat: null, lon: null));
      expect(item.position, isNull);
      expect(
        selectListings(
          data: _data(chambres: [_chambre(id: 1, lat: null, lon: null)]),
          filter: ChambreFilter.empty,
        ),
        hasLength(1),
      );
    });

    test('clés de marqueur distinctes entre chambre et immeuble de même id', () {
      expect(
        ChambreListing(_chambre(id: 7)).mapKey,
        isNot(ImmeubleListing(_immeuble(id: 7)).mapKey),
      );
    });
  });

  group('immeubleId — regroupement des marqueurs par immeuble', () {
    test('une chambre pointe l’immeuble qui la contient', () {
      // `_chambre` (voir le haut du fichier) fixe `immeubleId: 1`.
      expect(ChambreListing(_chambre(id: 1)).immeubleId, 1);
      expect(ChambreListing(_chambre(id: 2)).immeubleId, 1);
    });

    test('un immeuble entier pointe lui-même', () {
      expect(ImmeubleListing(_immeuble(id: 7)).immeubleId, 7);
    });
  });

  group('matchesText — le périmètre annoncé par la barre de recherche', () {
    final c = _chambre(id: 1, nom: 'Chambre 2', immeuble: 'Les Tilleuls');

    test('trouve par ville, code postal, département et région', () {
      for (final q in ['caen', '14000', 'calvados', 'normandie']) {
        expect(
          matchesText(q, chambreSearchFields(c)),
          isTrue,
          reason: 'la barre annonce « $q » comme critère accepté',
        );
      }
    });

    test('trouve par nom de chambre et nom d’immeuble, sans casse', () {
      expect(matchesText('TILLEULS', chambreSearchFields(c)), isTrue);
      expect(matchesText('chambre 2', chambreSearchFields(c)), isTrue);
    });

    test('une requête vide ne retranche rien', () {
      expect(matchesText('   ', chambreSearchFields(c)), isTrue);
    });

    test('ce qui ne correspond pas est bien écarté', () {
      expect(matchesText('marseille', chambreSearchFields(c)), isFalse);
    });
  });
}
