import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/locataires/locataire_profil.dart'
    show locataireNavTitle;

// L'AppBar mobile du locataire portait un « Mon Espace » fixe : elle dit
// maintenant la section affichée (et le sous-menu des sections à onglets).
void main() {
  test('une section = un titre', () {
    expect(locataireNavTitle(0), 'Rechercher location');
    expect(locataireNavTitle(1), 'Tableau de bord');
    expect(locataireNavTitle(3), 'Mes discussions');
    expect(locataireNavTitle(5), 'Mes Finances');
    expect(locataireNavTitle(6), 'Mon Profil');
  });

  test('sous-menus de « Documents » et « État des lieux »', () {
    expect(locataireNavTitle(4, docSub: 0), 'Mes baux');
    expect(locataireNavTitle(4, docSub: 1), 'Garants');
    expect(locataireNavTitle(4, docSub: 3), 'Mon dossier');
    expect(locataireNavTitle(2, edlSub: 1), 'État des lieux · Entrée');
  });

  test('indices hors bornes : repli sûr, jamais d\'exception', () {
    expect(locataireNavTitle(4, docSub: 99), 'Mon dossier');
    expect(locataireNavTitle(2, edlSub: -3), 'État des lieux · Vision générale');
    expect(locataireNavTitle(42), 'HabitaFrance');
  });
}
