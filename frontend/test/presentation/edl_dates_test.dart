import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/edl_dates.dart';

void main() {
  group('bailEndDate : début + durée − 1 jour', () {
    test('cas nominaux', () {
      expect(bailEndDate(DateTime(2026, 12, 1), 12), DateTime(2027, 11, 30));
      expect(bailEndDate(DateTime(2026, 3, 15), 12), DateTime(2027, 3, 14));
      expect(bailEndDate(DateTime(2026, 1, 1), 12), DateTime(2026, 12, 31));
      expect(bailEndDate(DateTime(2026, 9, 1), 36), DateTime(2029, 8, 31));
    });

    test('jour inexistant dans le mois d\'arrivée : ramené au dernier jour', () {
      // 31/01 + 1 mois → anniversaire 28/02 → fin 27/02
      expect(bailEndDate(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 27));
      // année bissextile : anniversaire 29/02 → fin 28/02
      expect(bailEndDate(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 28));
      // 29/02/2028 + 12 → anniversaire 28/02/2029 → fin 27/02/2029
      expect(bailEndDate(DateTime(2028, 2, 29), 12), DateTime(2029, 2, 27));
      // 29/02/2028 + 48 → 29/02/2032 existe → fin 28/02/2032
      expect(bailEndDate(DateTime(2028, 2, 29), 48), DateTime(2032, 2, 28));
      // 31/03 + 1 → 30/04 → fin 29/04
      expect(bailEndDate(DateTime(2026, 3, 31), 1), DateTime(2026, 4, 29));
      // Deux débuts distincts peuvent partager la même fin (règle documentée).
      expect(bailEndDate(DateTime(2026, 1, 30), 1), DateTime(2026, 2, 27));
    });

    test('début le 1er : fin = dernier jour du mois précédent l\'anniversaire', () {
      expect(bailEndDate(DateTime(2026, 3, 1), 1), DateTime(2026, 3, 31));
      expect(bailEndDate(DateTime(2028, 3, 1), 12), DateTime(2029, 2, 28));
      expect(bailEndDate(DateTime(2027, 3, 1), 12), DateTime(2028, 2, 29));
    });

    test('ignore l\'heure et gère durée ≤ 0', () {
      expect(
        bailEndDate(DateTime(2026, 12, 1, 23, 59), 12),
        DateTime(2027, 11, 30),
      );
      expect(bailEndDate(DateTime(2026, 5, 10, 8), 0), DateTime(2026, 5, 10));
      expect(bailEndDate(DateTime(2026, 5, 10), -3), DateTime(2026, 5, 10));
    });

    test('durée atypique (9 mois) traverse l\'année', () {
      expect(bailEndDate(DateTime(2026, 9, 1), 9), DateTime(2027, 5, 31));
    });
  });

  group('defaultBailStart', () {
    final today = DateTime(2026, 11, 16, 14, 30);
    test('EDL d\'entrée prioritaire', () {
      expect(
        defaultBailStart(
          edlEntreeDate: DateTime(2026, 12, 1, 9),
          dateEffet: DateTime(2027, 1, 1),
          today: today,
        ),
        DateTime(2026, 12, 1),
      );
    });
    test('sinon date d\'effet', () {
      expect(
        defaultBailStart(dateEffet: DateTime(2027, 1, 1), today: today),
        DateTime(2027, 1, 1),
      );
    });
    test('sinon aujourd\'hui (sans heure)', () {
      expect(defaultBailStart(today: today), DateTime(2026, 11, 16));
    });
  });

  group('defaultBailDuree', () {
    test('chambre > immeuble > 12', () {
      expect(defaultBailDuree(chambre: 9, immeuble: 36), 9);
      expect(defaultBailDuree(chambre: null, immeuble: 36), 36);
      expect(defaultBailDuree(chambre: 0, immeuble: 24), 24);
      expect(defaultBailDuree(), 12);
      expect(defaultBailDuree(chambre: -1, immeuble: 0), 12);
    });
  });

  group('defaultEdlDate / defaultCleDate', () {
    final today = DateTime(2026, 11, 16, 14);
    test('date d\'effet si connue, sinon aujourd\'hui', () {
      expect(defaultEdlDate(today: today), DateTime(2026, 11, 16));
      expect(
        defaultEdlDate(dateEffet: DateTime(2027, 2, 1), today: today),
        DateTime(2027, 2, 1),
      );
    });
    test('clé : date de l\'EDL, sinon aujourd\'hui', () {
      expect(
        defaultCleDate(edlDate: DateTime(2026, 12, 1, 10), today: today),
        DateTime(2026, 12, 1),
      );
      expect(defaultCleDate(today: today), DateTime(2026, 11, 16));
    });
  });

  group('bailDateWarnings', () {
    final fin = DateTime(2026, 11, 16, 10);
    test('aucun avertissement si cohérent', () {
      expect(
        bailDateWarnings(
          edlDate: DateTime(2026, 11, 16),
          dateFinalisation: fin,
          dateDebut: DateTime(2026, 11, 16),
          isEntree: true,
        ),
        isEmpty,
      );
      expect(
        bailDateWarnings(
          edlDate: null,
          dateFinalisation: fin,
          dateDebut: DateTime(2020, 1, 1),
          isEntree: true,
        ),
        isEmpty,
      );
    });
    test('finalisation avant l\'EDL (EDL futur)', () {
      final w = bailDateWarnings(
        edlDate: DateTime(2026, 12, 1),
        dateFinalisation: fin,
        dateDebut: DateTime(2026, 12, 1),
        isEntree: true,
      );
      expect(w, hasLength(1));
      expect(w.single, contains('finalisation'));
      expect(w.single, contains('16/11/2026'));
      expect(w.single, contains('01/12/2026'));
    });
    test('début de bail avant l\'EDL d\'entrée, pas pour une sortie', () {
      final args = (
        edl: DateTime(2026, 11, 10),
        debut: DateTime(2026, 11, 1),
      );
      final entree = bailDateWarnings(
        edlDate: args.edl,
        dateFinalisation: fin,
        dateDebut: args.debut,
        isEntree: true,
      );
      expect(entree, hasLength(1));
      expect(entree.single, contains('début du bail'));
      expect(
        bailDateWarnings(
          edlDate: args.edl,
          dateFinalisation: fin,
          dateDebut: args.debut,
          isEntree: false,
        ),
        isEmpty,
      );
    });
  });
}
