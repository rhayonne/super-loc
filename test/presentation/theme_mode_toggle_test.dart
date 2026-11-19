import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/theme_mode_toggle.dart';
import 'package:habitafrance/theme/app_colors.dart';

/// Rend l'interrupteur seul et renvoie le centre de la pastille rapporté au
/// centre de la piste : négatif = pastille à gauche, positif = à droite.
Future<double> _decalagePastille(
  WidgetTester tester, {
  required bool dark,
  bool compact = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ThemeSwitchTrack(dark: dark, compact: compact, busy: false),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final piste = tester.getCenter(find.byType(ThemeSwitchTrack));
  // La pastille est le seul Container circulaire du sous-arbre.
  final pastille = find.descendant(
    of: find.byType(ThemeSwitchTrack),
    matching: find.byWidgetPredicate((w) {
      final d = w is Container ? w.decoration : null;
      return d is BoxDecoration && d.shape == BoxShape.circle;
    }),
  );
  return tester.getCenter(pastille).dx - piste.dx;
}

void main() {
  group('confirmation de la bascule', () {
    test('courte (≤ 70 caractères) et 4 s', () {
      for (final dark in [true, false]) {
        expect(
            themeToggleConfirmation(dark: dark).length, lessThanOrEqualTo(70));
      }
      expect(kThemeToggleSnackDuration, const Duration(seconds: 4));
    });
  });

  group('ThemeSwitchTrack — la position dit l’état', () {
    testWidgets('clair : pastille à gauche, soleil ; sombre : à droite, lune',
        (tester) async {
      final clair = await _decalagePastille(tester, dark: false);
      expect(clair, lessThan(0), reason: 'thème clair = position « éteint »');
      expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
      expect(find.byIcon(Icons.nightlight_round), findsNothing);

      final sombre = await _decalagePastille(tester, dark: true);
      expect(sombre, greaterThan(0), reason: 'thème sombre = position « allumé »');
      expect(find.byIcon(Icons.nightlight_round), findsOneWidget);
      expect(find.byIcon(Icons.wb_sunny_rounded), findsNothing);
    });

    testWidgets('la piste change de couleur avec l’état', (tester) async {
      Future<Color?> fond({required bool dark}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ThemeSwitchTrack(dark: dark, compact: false, busy: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final c = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(ThemeSwitchTrack),
            matching: find.byType(AnimatedContainer),
          ),
        );
        return (c.decoration as BoxDecoration).color;
      }

      expect(await fond(dark: false), AppColors.dayTrack);
      expect(await fond(dark: true), AppColors.nightTrack);
    });

    testWidgets('replié : dessin réduit, mais jamais élargi au-delà de 64 px',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              // La barre latérale repliée fait 64 px : le dessin doit y tenir.
              width: 64,
              child: ThemeSwitchTrack(dark: true, compact: true, busy: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(ThemeSwitchTrack)).width,
        lessThanOrEqualTo(64),
      );
    });
  });
}
