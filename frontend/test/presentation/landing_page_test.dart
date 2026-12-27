import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/presentation/landing/landing_page.dart';

/// La page d'accueil publique est la première chose que voit un visiteur de
/// takolok.fr : ce qui est testé ici, c'est qu'elle **emmène quelque part**.
/// Le reste (couleurs, inclinaison des papiers) suit le thème et n'a pas à être
/// figé dans un test.
Widget _host(
  Widget child, {
  double width = 1280,
  double height = 2400,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: Size(width, height)),
    child: child,
  ),
);

/// La page défile : un élément hors écran ne reçoit pas de tap. On l'amène
/// d'abord dans le viewport, comme le ferait la personne qui scrolle.
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pump();
}

void main() {
  group('LandingPage', () {
    testWidgets('dit ce que fait le service et propose les deux portes',
        (t) async {
      await t.pumpWidget(_host(LandingPage(onSearch: (_) {}, onPublish: () {})));

      expect(find.textContaining('zéro paperasse'), findsOneWidget);
      expect(find.text('Sur le frigo de la coloc'), findsOneWidget);
      // Les quatre étapes du frigo.
      for (final etape in [
        '1. on se trouve',
        '2. on papote',
        '3. on signe',
        '4. on est chez soi',
      ]) {
        expect(find.text(etape), findsOneWidget, reason: etape);
      }
      // Une porte pour qui cherche, une pour qui loue.
      expect(find.text('Je cherche'), findsOneWidget);
      expect(find.text('Publier mon annonce'), findsOneWidget);
    });

    testWidgets('les réponses de la conversation partent dans le filtre',
        (t) async {
      ChambreFilter? recu;
      await t.pumpWidget(
        _host(LandingPage(onSearch: (f) => recu = f, onPublish: () {})),
      );

      await _tap(t, find.text('Rennes'));
      await _tap(t, find.text('800 €'));

      // Le bouton reprend la ville choisie : le visiteur voit où il va.
      expect(find.text('Voir les chambres à Rennes'), findsOneWidget);

      await _tap(t, find.text('Voir les chambres à Rennes'));
      expect(recu, isNotNull);
      expect(recu!.city, 'Rennes');
      expect(recu!.prixMax, 800);
    });

    testWidgets('« Je cherche » ouvre tout le catalogue, sans filtre',
        (t) async {
      ChambreFilter? recu;
      await t.pumpWidget(
        _host(LandingPage(onSearch: (f) => recu = f, onPublish: () {})),
      );

      await _tap(t, find.text('Je cherche'));
      expect(recu, ChambreFilter.empty);
    });

    testWidgets('« Publier mon annonce » appelle le parcours propriétaire',
        (t) async {
      var publications = 0;
      await t.pumpWidget(
        _host(LandingPage(onSearch: (_) {}, onPublish: () => publications++)),
      );

      await _tap(t, find.text('Publier mon annonce'));
      expect(publications, 1);
    });

    testWidgets('tient sur un téléphone de 360 px sans débordement',
        (t) async {
      await t.pumpWidget(
        _host(
          LandingPage(onSearch: (_) {}, onPublish: () {}),
          width: 360,
          height: 3200,
        ),
      );
      expect(debordements(t), isEmpty);
    });
  });
}

/// Les débordements de mise en page remontent comme exceptions de rendu : on
/// les lit plutôt que de les laisser passer en silence.
Iterable<Object> debordements(WidgetTester t) {
  final erreurs = <Object>[];
  while (true) {
    final e = t.takeException();
    if (e == null) break;
    erreurs.add(e);
  }
  return erreurs;
}
