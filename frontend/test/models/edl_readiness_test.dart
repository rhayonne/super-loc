import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/edl_readiness.dart';

void main() {
  group('EdlReadiness.completezMessage (infobulle « Finaliser et signer » grisé)', () {
    test('sans locataire ni configuration : liste tout, locataire en tête', () {
      final manquants = EdlReadiness.missing(
        avenantWindowDays: null,
        bailAvecGarant: null,
        garantsCount: 0,
        cautionMode: null,
      ).map((r) => r.label);
      expect(
        EdlReadiness.completezMessage(hasLocataire: false, manquants: manquants),
        "Complétez : Locataire, Fenêtre d'avenant, Bail avec ou sans garant, "
        'Mode de règlement de la caution',
      );
    });

    test('locataire absent seul', () {
      expect(
        EdlReadiness.completezMessage(hasLocataire: false, manquants: const []),
        'Complétez : Locataire',
      );
    });

    test('rien ne manque : message vide (pas d\'infobulle)', () {
      expect(
        EdlReadiness.completezMessage(hasLocataire: true, manquants: const []),
        '',
      );
    });
  });
}
