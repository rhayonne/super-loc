import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_section_label.dart';

void main() {
  test('« CHAMBRE — CHAMBRE TEST A » → « Chambre Test A » (un nom, casse normale)', () {
    expect(edlSectionDisplayName('CHAMBRE — CHAMBRE TEST A'), 'Chambre Test A');
  });

  test('pièces en capitales → casse normale, accents conservés', () {
    expect(edlSectionDisplayName('SÉJOUR'), 'Séjour');
    expect(edlSectionDisplayName('ENTRÉE ET PLACARD'), 'Entrée Et Placard');
    expect(edlSectionDisplayName("SALLE D'EAU"), "Salle D'Eau");
  });

  test('un nom saisi à la main garde sa casse', () {
    expect(edlSectionDisplayName("Salle d'eau Nord"), "Salle d'eau Nord");
  });

  test('préfixe seul ou vide : rendu inchangé', () {
    expect(edlSectionDisplayName('CHAMBRE — '), 'Chambre —');
    expect(edlSectionDisplayName(''), '');
  });
}
