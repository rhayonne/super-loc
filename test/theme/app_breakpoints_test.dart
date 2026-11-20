import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';

void main() {
  group('tableau d\'EDL du propriétaire → cartes', () {
    test('1008 px (fenêtre 1248 px, sidebar déployée) : cartes, pas tableau', () {
      // Régression QA : la colonne IMMEUBLE était écrasée à ~50 px.
      expect(AppBreakpoints.edlProprietaireUsesCards(1008), isTrue);
    });

    test('limite : < 1300 cartes, >= 1300 tableau', () {
      expect(AppBreakpoints.edlProprietaireTableToCards, 1300);
      expect(AppBreakpoints.edlProprietaireUsesCards(1299.9), isTrue);
      expect(AppBreakpoints.edlProprietaireUsesCards(1300), isFalse);
      expect(AppBreakpoints.edlProprietaireUsesCards(1600), isFalse);
    });

    test('toujours en cartes sous le seuil générique tableau → cartes', () {
      expect(AppBreakpoints.edlProprietaireTableToCards,
          greaterThanOrEqualTo(AppBreakpoints.tableToCards));
      expect(AppBreakpoints.edlProprietaireUsesCards(AppBreakpoints.tableToCards - 1),
          isTrue);
    });
  });
}
