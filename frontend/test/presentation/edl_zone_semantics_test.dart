import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/users/proprietaires/etat_de_lieux_page.dart'
    show edlZoneSemanticLabel;

// Audit M9 : les zones cliquables du plan de la chambre (murs, plafond, sol)
// doivent être annoncées « Mur du fond, 2 observations » (lecteur d'écran +
// infobulle) — avant, seul un « 2 obs. » de 9 px les distinguait.
void main() {
  test('0, 1 et N observations', () {
    expect(edlZoneSemanticLabel('Mur du fond', 0), 'Mur du fond, aucune observation');
    expect(edlZoneSemanticLabel('Mur du fond', 1), 'Mur du fond, 1 observation');
    expect(edlZoneSemanticLabel('Sol', 3), 'Sol, 3 observations');
  });
}
