import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/contrat_archives.dart';
import 'package:habitafrance/data/models/contrat_archive.dart';

Map<String, dynamic> row({String type = 'individuel'}) => {
      'id': 7,
      'edl_entree_id': 4,
      'edl_sortie_id': 9,
      'proprietaire_id': 'p1',
      'locataire_id': 'l1',
      'immeuble_id': 1,
      'chambre_id': 2,
      'archived_at': '2026-11-17T10:00:00Z',
      'snapshot': {
        'type_bail': type,
        'proprietaire': {'id': 'p1', 'nom': 'Camille D.'},
        'preneurs': [
          {'locataire_id': 'l1', 'nom': 'Lucas M.'},
          {'nom': '  '},
        ],
        'garants': [{'nom': 'X'}],
        'immeuble': {'nom': 'Résidence', 'adresse': '1 rue A', 'ville': 'Caen', 'code_postal': '14000'},
        'chambre': {'nom': 'Ch 1'},
        'loyer': 450,
        'depot_garantie_mois': 1,
        'dates': {'entree_edl': '2026-01-05', 'sortie_edl': '2026-10-30'},
      },
      'documents': {
        'edl_collectif_entree_id': 3,
        'bail': {'signe': true},
      },
    };

void main() {
  test('fromMap lit snapshot et documents', () {
    final a = ContratArchive.fromMap(row());
    expect(a.lieuLabel, 'Résidence · Ch 1');
    expect(a.adresse, '1 rue A, 14000 Caen');
    expect(a.preneursNoms, ['Lucas M.']);
    expect(a.garantsCount, 1);
    expect(a.loyer, 450.0);
    expect(a.isIndividuel, isTrue);
    expect(a.bailSigne, isTrue);
    expect(a.collectifEntreeId, 3);
    expect(a.collectifSortieId, isNull);
    expect(a.dateSortie, DateTime.parse('2026-10-30'));
  });

  test('tolère un snapshot vide', () {
    final a = ContratArchive.fromMap({
      'id': 1,
      'edl_sortie_id': 2,
      'proprietaire_id': 'p',
      'snapshot': null,
      'documents': null,
      'archived_at': null,
    });
    expect(a.lieuLabel, 'Bien');
    expect(a.adresse, isNull);
    expect(a.preneursNoms, isEmpty);
    expect(a.bailSigne, isFalse);
  });

  test('parseRows convertit une liste de lignes brutes', () {
    final list = ContratArchivesDatasource.parseRows([row(), row(type: 'location')]);
    expect(list.length, 2);
    expect(list[1].isIndividuel, isFalse);
  });
}
