import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/pieces_communes_seed.dart';
import 'package:habitafrance/presentation/widgets/pieces_communes_selector.dart';

Future<void> _pump(
  WidgetTester tester,
  ImmeubleDraft draft, {
  bool? meuble,
  double largeur = 1000,
}) async {
  tester.view.physicalSize = Size(largeur, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => PiecesCommunesSelector(
              draft: draft,
              meuble: meuble,
              onChanged: () => setState(() {}),
            ),
          ),
        ),
      ),
    ),
  );
}

bool _coche(WidgetTester tester, String nom) =>
    tester.widget<Checkbox>(find.byKey(ValueKey('piece_commune_$nom'))).value ==
    true;

void main() {
  testWidgets('création : le jeu minimal de pièces est déjà coché', (
    tester,
  ) async {
    final draft = ImmeubleDraft.avecPiecesParDefaut();
    await _pump(tester, draft, meuble: false);

    for (final nom in ['Séjour', 'Cuisine', 'Salle de bain', 'WC']) {
      expect(_coche(tester, nom), isTrue, reason: nom);
    }
    for (final nom in ['Entrée et Placard', 'Arrière cuisine', 'Balcon']) {
      expect(_coche(tester, nom), isFalse, reason: nom);
    }
    expect(
      find.text("4 pièces seront créées à l'enregistrement."),
      findsOneWidget,
    );
  });

  testWidgets('une pièce cochée par défaut se décoche', (tester) async {
    final draft = ImmeubleDraft.avecPiecesParDefaut();
    await _pump(tester, draft, meuble: false);

    await tester.tap(find.byKey(const ValueKey('piece_commune_WC')));
    await tester.pump();

    expect(_coche(tester, 'WC'), isFalse);
    expect(draft.pieces.map((p) => p.nom), isNot(contains('WC')));
    expect(
      find.text("3 pièces seront créées à l'enregistrement."),
      findsOneWidget,
    );
  });

  testWidgets('tout décocher : le récapitulatif dit que rien ne sera créé', (
    tester,
  ) async {
    final draft = ImmeubleDraft.avecPiecesParDefaut();
    await _pump(tester, draft, meuble: false);
    for (final nom in kPiecesCommunesParDefaut) {
      await tester.tap(find.byKey(ValueKey('piece_commune_$nom')));
      await tester.pump();
    }
    expect(draft.pieces, isEmpty);
    expect(find.text('Aucune pièce commune ne sera créée.'), findsOneWidget);
  });

  testWidgets('cocher une pièce de plus l\'ajoute au brouillon', (
    tester,
  ) async {
    final draft = ImmeubleDraft.avecPiecesParDefaut();
    await _pump(tester, draft, meuble: false);
    await tester.tap(find.byKey(const ValueKey('piece_commune_Balcon')));
    await tester.pump();
    expect(draft.pieces.map((p) => p.nom), contains('Balcon'));
    expect(
      find.text("5 pièces seront créées à l'enregistrement."),
      findsOneWidget,
    );
  });

  testWidgets('non meublé : pas d\'option « inventaire allégé »', (
    tester,
  ) async {
    await _pump(tester, ImmeubleDraft.avecPiecesParDefaut(), meuble: false);
    expect(find.byKey(const ValueKey('inventaire_allege')), findsNothing);
    await _pump(tester, ImmeubleDraft.avecPiecesParDefaut(), meuble: null);
    expect(find.byKey(const ValueKey('inventaire_allege')), findsNothing);
  });

  testWidgets('meublé : le nombre d\'articles est annoncé, l\'option allégée '
      'le réduit', (tester) async {
    final draft = ImmeubleDraft.avecPiecesParDefaut();
    await _pump(tester, draft, meuble: true);

    final complet = PiecesCommunesSelector.recap(draft, true).articles;
    expect(complet, greaterThan(100));
    expect(
      find.text(
        "4 pièces et $complet articles d'inventaire seront créés à "
        "l'enregistrement.",
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('inventaire_allege')));
    await tester.pump();

    expect(draft.inventaireAllege, isTrue);
    final allege = PiecesCommunesSelector.recap(draft, true).articles;
    expect(allege, lessThan(complet));
    expect(
      find.text(
        "4 pièces et $allege articles d'inventaire seront créés à "
        "l'enregistrement.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('écran étroit (360 px) : aucune erreur de mise en page', (
    tester,
  ) async {
    await _pump(
      tester,
      ImmeubleDraft.avecPiecesParDefaut(),
      meuble: true,
      largeur: 360,
    );
    expect(tester.takeException(), isNull);
    expect(_coche(tester, 'Séjour'), isTrue);
  });
}
