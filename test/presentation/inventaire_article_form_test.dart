import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/inventaire.dart';
import 'package:habitafrance/data/models/piece.dart';
import 'package:habitafrance/presentation/users/proprietaires/inventaire_page.dart';

final _immeuble = ImmeublesModel.fromMap({
  'id': 4,
  'name': 'Résidence Test',
  'owner_id': 'uuid-owner',
  'is_active': true,
  'bail_location': false,
  'bail_individuel': true,
});

ChambreModel _chambre(int id, String nom) => ChambreModel.fromMap({
  'id': id,
  'immeuble_id': 4,
  'room_name': nom,
  'is_active': true,
  'est_loue': false,
});

final _bundle = InventaireFormBundle(
  immeubles: [_immeuble],
  allChambres: [_chambre(1, 'Chambre Jardin'), _chambre(2, 'Chambre Rue')],
  allPieces: [
    PieceModel(
      id: 9,
      immeubleId: 4,
      nom: 'Cuisine',
      photos: const [],
      createdAt: DateTime(2026, 11, 1),
    ),
  ],
  refs: const [
    MeubleReferenceModel(id: 2, nom: 'Lit double', categorie: 'Literie'),
    MeubleReferenceModel(id: 3, nom: 'Bureau', categorie: 'Mobilier'),
    MeubleReferenceModel(
      id: 31,
      nom: 'Réfrigérateur',
      categorie: 'Électroménager',
    ),
  ],
  categories: const ['Literie', 'Mobilier', 'Électroménager'],
);

class _Harness {
  final created = <InventaireModel>[];
  final closes = <bool>[];
  Object? createError;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  InventaireModel? existing,
  double largeur = 1000,
}) async {
  tester.view.physicalSize = Size(largeur, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final h = _Harness();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InventaireArticleForm(
          existing: existing,
          prefilledImmeubleId: 4,
          onClose: h.closes.add,
          bundleLoader: () async => _bundle,
          createArticle: (a) async {
            if (h.createError != null) throw h.createError!;
            h.created.add(a);
          },
          existingLister: (_) async => const [],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return h;
}

Finder get _nomField => find.byType(TextField).first;
Finder get _continuer => find.byKey(const ValueKey('article_ajouter_continuer'));
Finder get _enregistrer => find.byKey(const ValueKey('article_enregistrer'));

String _nomTexte(WidgetTester tester) =>
    tester.widget<TextField>(_nomField).controller!.text;

Future<void> _choisirChambre(WidgetTester tester, String nom) async {
  await tester.tap(find.byType(DropdownButtonFormField<ChambreModel>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(nom).last);
  await tester.pumpAndSettle();
}

Future<void> _cocherAnnonce(WidgetTester tester) async {
  final tile = find.widgetWithText(CheckboxListTile, "Afficher dans l'annonce");
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
}

bool _annonceCochee(WidgetTester tester) =>
    tester
        .widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, "Afficher dans l'annonce"),
        )
        .value ==
    true;

void main() {
  testWidgets('création : « Ajouter et continuer » à côté de « Enregistrer », '
      'visibles sans défiler', (tester) async {
    await _pump(tester);
    expect(find.text('Ajouter et continuer'), findsOneWidget);
    expect(find.text('Enregistrer'), findsOneWidget);
    // Barre collante : les deux boutons sont dans l'écran dès l'ouverture.
    final ecran = tester.view.physicalSize.height;
    expect(tester.getBottomLeft(_continuer).dy, lessThanOrEqualTo(ecran));
    expect(tester.getBottomLeft(_enregistrer).dy, lessThanOrEqualTo(ecran));
    // Côte à côte (même ligne) sur un écran large.
    expect(
      tester.getTopLeft(_continuer).dy,
      tester.getTopLeft(_enregistrer).dy,
    );
    expect(
      tester.getTopLeft(_continuer).dx,
      lessThan(tester.getTopLeft(_enregistrer).dx),
    );
  });

  testWidgets('« Ajouter et continuer » enregistre, vide l\'article et garde '
      'immeuble + chambre + case annonce', (tester) async {
    final h = await _pump(tester);

    await tester.enterText(_nomField, 'Lit double');
    await _choisirChambre(tester, 'Chambre Rue');
    await _cocherAnnonce(tester);
    await tester.tap(_continuer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Enregistré, au bon endroit, rattaché au catalogue.
    expect(h.created.length, 1);
    expect(h.created.single.immeubleId, 4);
    expect(h.created.single.chambreId, 2);
    expect(h.created.single.pieceId, isNull);
    expect(h.created.single.meubleRefId, 2);
    expect(h.created.single.dansAnnonce, isTrue);

    // Le formulaire reste ouvert, avec une confirmation discrète.
    expect(h.closes, isEmpty);
    expect(
      find.text('Article ajouté : Lit double (Chambre Rue)'),
      findsOneWidget,
    );
    expect(find.text('Ajouter un article'), findsOneWidget);

    // Article vidé…
    expect(_nomTexte(tester), isEmpty);
    // …emplacement et case conservés.
    expect(find.text('Résidence Test'), findsOneWidget);
    expect(find.text('Chambre Rue'), findsOneWidget);
    expect(_annonceCochee(tester), isTrue);

    // Deuxième article sans rien re-choisir, puis « Enregistrer » ferme.
    await tester.enterText(_nomField, 'Lampe de chevet');
    await tester.tap(_enregistrer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(h.created.length, 2);
    expect(h.created.last.chambreId, 2);
    expect(h.created.last.nomCustom, 'Lampe de chevet'); // nom libre
    expect(h.created.last.meubleRefId, isNull);
    expect(h.created.last.dansAnnonce, isTrue);
    expect(h.closes, [true]);
  });

  testWidgets('la pièce choisie est conservée aussi', (tester) async {
    final h = await _pump(tester);
    await tester.enterText(_nomField, 'Réfrigérateur');
    await tester.tap(find.byType(DropdownButtonFormField<PieceModel>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuisine').last);
    await tester.pumpAndSettle();
    await tester.tap(_continuer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(h.created.single.pieceId, 9);
    expect(h.created.single.chambreId, isNull);
    expect(h.created.single.meubleRefId, 31);
    expect(find.text('Article ajouté : Réfrigérateur (Cuisine)'), findsOneWidget);
    expect(find.text('Cuisine'), findsOneWidget);
    expect(_nomTexte(tester), isEmpty);
  });

  testWidgets('quantité, valeur et description repartent de zéro', (
    tester,
  ) async {
    await _pump(tester);
    await tester.enterText(_nomField, 'Bureau');
    await tester.enterText(find.byType(TextField).at(2), '3'); // quantité
    await tester.enterText(find.byType(TextField).at(3), 'Rayé'); // description
    await tester.tap(_continuer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text, '1');
    expect(tester.widget<TextField>(find.byType(TextField).at(3)).controller!.text, isEmpty);
  });

  testWidgets('fermer après un ajout recharge la liste (sans pop-up de '
      'modifications non enregistrées)', (tester) async {
    final h = await _pump(tester);
    await tester.enterText(_nomField, 'Bureau');
    await tester.tap(_continuer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(h.closes, [true]);
  });

  testWidgets('fermer sans rien avoir ajouté ne recharge pas', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(h.closes, [false]);
  });

  testWidgets('sans nom : rien n\'est enregistré, message clair', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(_continuer);
    await tester.pump();
    expect(h.created, isEmpty);
    expect(find.text("Saisissez le nom de l'article."), findsOneWidget);
    expect(find.textContaining('Article ajouté'), findsNothing);
  });

  testWidgets('échec de l\'enregistrement : la saisie n\'est pas perdue', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.createError = Exception('SocketException: Failed host lookup');
    await tester.enterText(_nomField, 'Bureau');
    await tester.tap(_continuer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(_nomTexte(tester), 'Bureau');
    // Message lisible en français (userMessage), jamais l'exception brute.
    expect(find.textContaining('Connexion impossible'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.textContaining('Article ajouté'), findsNothing);
    expect(h.closes, isEmpty);
  });

  testWidgets('édition : pas de « Ajouter et continuer »', (tester) async {
    await _pump(
      tester,
      existing: InventaireModel(
        id: 77,
        immeubleId: 4,
        nomCustom: 'Vieux fauteuil',
        photos: const [],
        createdAt: DateTime(2026, 11, 1),
      ),
    );
    expect(find.text('Ajouter et continuer'), findsNothing);
    expect(find.text('Enregistrer les modifications'), findsOneWidget);
  });

  testWidgets('écran étroit (360 px) : les deux boutons s\'empilent, sans '
      'débordement', (tester) async {
    await _pump(tester, largeur: 360);
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(_continuer).dy,
      lessThan(tester.getTopLeft(_enregistrer).dy),
    );
    // Cible tactile ≥ 44 px.
    expect(tester.getSize(_continuer).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(_enregistrer).height, greaterThanOrEqualTo(44));
  });

  group('pré-sélection après création de chambre (initial*)', () {
    Future<void> pumpInitial(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventaireArticleForm(
              initialImmeubleId: 4,
              initialChambreId: 2,
              onClose: (_) {},
              bundleLoader: () async => _bundle,
              createArticle: (a) async {},
              existingLister: (_) async => const [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('immeuble ET chambre sont déjà choisis', (tester) async {
      await pumpInitial(tester);
      expect(find.text('Résidence Test'), findsWidgets);
      expect(find.text('Chambre Rue'), findsWidgets);
    });

    testWidgets('la pré-sélection ne verrouille pas les sélecteurs',
        (tester) async {
      await pumpInitial(tester);
      final immDd = tester.widget<DropdownButtonFormField<ImmeublesModel>>(
        find.byType(DropdownButtonFormField<ImmeublesModel>),
      );
      expect(immDd.onChanged, isNotNull);
      final chDd = tester.widget<DropdownButtonFormField<ChambreModel>>(
        find.byType(DropdownButtonFormField<ChambreModel>),
      );
      expect(chDd.onChanged, isNotNull);
    });
  });
}
