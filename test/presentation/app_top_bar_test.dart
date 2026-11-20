import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';

Future<double> _hauteurBarre(
  WidgetTester tester, {
  Widget? trailing,
  double width = 1200,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: Column(
            children: [AppTopBar(title: 'Écran', trailing: trailing)],
          ),
        ),
      ),
    ),
  );
  return tester.getSize(find.byType(AppTopBar)).height;
}

void main() {
  group('AppTopBar — un seul gabarit pour tout l’app', () {
    testWidgets('la barre sans action a la même hauteur qu’avec des boutons',
        (tester) async {
      // C'est la régression signalée : « Messages » (sans bouton) rendait une
      // barre plus basse que « Mes Propriétés » (avec boutons), donc la mise en
      // page sautait en changeant de menu.
      final sansAction = await _hauteurBarre(tester);
      final avecAction = await _hauteurBarre(
        tester,
        trailing: AppButton.primary(
          icon: Icons.add,
          label: 'Ajouter',
          onPressed: () {},
        ),
      );

      expect(sansAction, avecAction);
    });

    testWidgets('le titre et les actions cohabitent sur une ligne en large',
        (tester) async {
      await _hauteurBarre(
        tester,
        trailing: AppButton.primary(
          icon: Icons.add,
          label: 'Ajouter',
          onPressed: () {},
        ),
      );

      final titre = tester.getRect(find.text('Écran'));
      final bouton = tester.getRect(find.text('Ajouter'));
      expect(bouton.left, greaterThan(titre.right),
          reason: 'les actions sont à droite du titre, pas en dessous');
    });

    testWidgets('en étroit, les actions passent sous le titre sans déborder',
        (tester) async {
      await _hauteurBarre(
        tester,
        width: 420,
        trailing: AppButton.primary(
          icon: Icons.add,
          label: 'Ajouter',
          onPressed: () {},
        ),
      );

      final titre = tester.getRect(find.text('Écran'));
      final bouton = tester.getRect(find.text('Ajouter'));
      expect(bouton.top, greaterThan(titre.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('un sous-titre ne casse pas le gabarit', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppTopBar(title: 'Écran', subtitle: 'Contexte'),
          ),
        ),
      );

      expect(find.text('Contexte'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('M8 : le titre est un en-tête sémantique (header)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AppTopBar(title: 'Mes Chambres')),
    ));
    final sem = tester.widget<Semantics>(find.byWidgetPredicate((w) =>
        w is Semantics &&
        w.properties.header == true &&
        w.child is Text &&
        (w.child as Text).data == 'Mes Chambres'));
    expect(sem.properties.header, isTrue);
  });

  testWidgets('barre chargée (wrapTrailing) : titre sur 2 lignes + infobulle',
      (tester) async {
    const titre = 'EDL — Résidence Les Tilleuls · Chambre 12 (colocation)';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppTopBar(
          title: titre,
          wrapTrailing: true,
          trailing: Wrap(children: const [Text('Enregistrer')]),
        ),
      ),
    ));
    final t = tester.widget<Text>(find.text(titre));
    expect(t.maxLines, 2);
    expect(find.byTooltip(titre), findsOneWidget);
  });

  testWidgets('barre normale : titre sur 1 ligne, sans infobulle', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AppTopBar(title: 'Mes Chambres')),
    ));
    expect(tester.widget<Text>(find.text('Mes Chambres')).maxLines, 1);
    expect(find.byTooltip('Mes Chambres'), findsNothing);
  });
}
