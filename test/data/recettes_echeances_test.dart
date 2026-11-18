import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/recettes.dart';

void main() {
  int months(DateTime d, {DateTime? fin, int? duree}) =>
      RecettesDatasource.computeBailMonths(
          debut: d, fin: fin, dureeBailMois: duree);

  group('computeBailMonths', () {
    test('01/12/2026 -> 30/11/2027 = 12 (bug W0-3 : donnait 11)', () {
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2027, 11, 30)), 12);
    });

    test('dates + durée 12 = 12 (durée prioritaire)', () {
      expect(
          months(DateTime(2026, 12, 1),
              fin: DateTime(2027, 11, 30), duree: 12),
          12);
    });

    test('la durée prime sur une date de fin incohérente', () {
      expect(
          months(DateTime(2026, 12, 1), fin: DateTime(2028, 11, 30), duree: 12),
          12);
    });

    test('durée seule = 12', () {
      expect(months(DateTime(2026, 12, 1), duree: 12), 12);
    });

    test('durée 0 ou négative est ignorée (repli sur fin)', () {
      expect(
          months(DateTime(2026, 12, 1), fin: DateTime(2027, 11, 30), duree: 0),
          12);
    });

    test('début 15/03 -> fin 14/03 N+1 = 12', () {
      expect(months(DateTime(2026, 3, 15), fin: DateTime(2027, 3, 14)), 12);
    });

    test('fin en milieu de mois : mois commencé = dû', () {
      // 01/12 -> 15/03 : 3 mois pleins + 15 jours => 4
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2027, 3, 15)), 4);
      // 01/12 -> 31/03 : exactement 4 mois
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2027, 3, 31)), 4);
    });

    test('fin le 1er du mois suivant = 13 (jour en plus ; fournir la durée)', () {
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2027, 12, 1)), 13);
      expect(
          months(DateTime(2026, 12, 1), fin: DateTime(2027, 12, 1), duree: 12),
          12);
    });

    test('fins de mois courts (31/01 -> 30/04, 28/02)', () {
      expect(months(DateTime(2027, 1, 31), fin: DateTime(2027, 4, 30)), 4);
      expect(months(DateTime(2027, 2, 1), fin: DateTime(2027, 2, 28)), 1);
      expect(months(DateTime(2028, 2, 1), fin: DateTime(2028, 2, 29)), 1);
    });

    test('bail de 3 ans (36 mois)', () {
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2029, 11, 30)), 36);
    });

    test('ni fin ni durée = 0 (missingDuree)', () {
      expect(months(DateTime(2026, 12, 1)), 0);
      expect(months(DateTime(2026, 12, 1), duree: 0), 0);
    });

    test('fin antérieure au début = 0 (invalide)', () {
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2026, 11, 30)), 0);
    });

    test('fin = début : minimum 1', () {
      expect(months(DateTime(2026, 12, 1), fin: DateTime(2026, 12, 1)), 1);
      expect(months(DateTime(2026, 12, 15), fin: DateTime(2026, 12, 15)), 1);
    });
  });

  group('echeanceResultFromRpc (réponse de la RPC generate_bail_echeances)', () {
    EcheanceGenResult map(Object? r) =>
        RecettesDatasource.echeanceResultFromRpc(r);

    test('mappe chaque code SQL vers l\'enum', () {
      expect(map({'result': 'generated', 'inserted': 13}),
          EcheanceGenResult.generated);
      expect(map({'result': 'already_exists', 'inserted': 0}),
          EcheanceGenResult.alreadyExists);
      expect(map({'result': 'bail_not_fully_signed'}),
          EcheanceGenResult.bailNotFullySigned);
      expect(map({'result': 'not_owner'}), EcheanceGenResult.notOwner);
      expect(map({'result': 'edl_not_found'}), EcheanceGenResult.edlNotFound);
      expect(map({'result': 'not_entree'}), EcheanceGenResult.notEntree);
      expect(map({'result': 'missing_date_debut'}),
          EcheanceGenResult.missingDateDebutBail);
      expect(map({'result': 'missing_loyer'}), EcheanceGenResult.missingLoyer);
      expect(map({'result': 'missing_duree'}), EcheanceGenResult.missingDuree);
    });

    test('réponse inconnue ou invalide : jamais un faux « généré »', () {
      expect(map({'result': 'nouveau_code'}), EcheanceGenResult.missingLoyer);
      expect(map(null), EcheanceGenResult.missingLoyer);
      expect(map('generated'), EcheanceGenResult.missingLoyer);
    });
  });
}
