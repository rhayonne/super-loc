import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/map_mode_toggle.dart';

Future<void> _pump(
  WidgetTester tester, {
  required double largeur,
  bool selected = false,
  VoidCallback? onTap,
}) async {
  tester.view.physicalSize = Size(largeur, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: MapModeToggle(
            selected: selected,
            onTap: onTap ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('MapModeToggle', () {
    testWidgets('sur grand écran : icône + libellé', (tester) async {
      await _pump(tester, largeur: 1200);
      expect(find.text('Voir la carte'), findsOneWidget);
    });

    testWidgets('sur téléphone : icône seule, mais infobulle conservée',
        (tester) async {
      // Le libellé est long ; le garder ferait défiler la barre de filtres
      // pour rien. L'infobulle porte alors l'explication.
      await _pump(tester, largeur: 360);
      expect(find.text('Voir la carte'), findsNothing);
      expect(find.byTooltip('Voir les annonces sur une carte'), findsOneWidget);
    });

    testWidgets('la cible tactile ne descend jamais sous 44 px',
        (tester) async {
      await _pump(tester, largeur: 360);
      final taille = tester.getSize(find.byType(MapModeToggle));
      expect(taille.height, greaterThanOrEqualTo(44));
      expect(taille.width, greaterThanOrEqualTo(44));
    });

    testWidgets('l’état sélectionné se voit — icône ET interrupteur',
        (tester) async {
      await _pump(tester, largeur: 1200, selected: true);
      expect(find.byIcon(Icons.map), findsOneWidget);
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.value, isTrue);
      expect(find.byTooltip('Revenir à la liste des annonces'), findsOneWidget);
    });

    testWidgets('l’interrupteur reflète toujours l’état, replié ou non',
        (tester) async {
      // La pilule repliée (téléphone) garde l'interrupteur — c'est justement
      // lui qui porte l'état quand le libellé texte a disparu.
      await _pump(tester, largeur: 360, selected: true);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await _pump(tester, largeur: 360, selected: false);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('l’interrupteur ne vole pas le tap au bouton', (tester) async {
      // Il est purement représentatif (IgnorePointer) : taper dessus doit
      // quand même déclencher le onTap de toute la pilule.
      var clics = 0;
      await _pump(tester, largeur: 1200, onTap: () => clics++);
      // `warnIfMissed: false` : le switch est justement invisible au hit-test
      // (`IgnorePointer`), donc flutter_test signalerait à tort un tap « manqué ».
      await tester.tap(find.byType(Switch), warnIfMissed: false);
      expect(clics, 1);
    });

    testWidgets('le clic notifie', (tester) async {
      var clics = 0;
      await _pump(tester, largeur: 1200, onTap: () => clics++);
      await tester.tap(find.byType(MapModeToggle));
      expect(clics, 1);
    });
  });
}
