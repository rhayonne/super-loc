import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/presentation/users/proprietaires/creer_chambre_page.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';
import 'package:material_ui/material_ui.dart';

/// Hôte avec les breakpoints de l'app (`ResponsiveFormWrapper` en a besoin).
Widget _host(Widget page) => MaterialApp(
      home: ResponsiveBreakpoints.builder(
        breakpoints: const [
          Breakpoint(start: 0, end: 450, name: MOBILE),
          Breakpoint(start: 451, end: 1024, name: TABLET),
          Breakpoint(start: 1025, end: 1920, name: DESKTOP),
          Breakpoint(start: 1921, end: double.infinity, name: '4K'),
        ],
        child: Scaffold(body: page),
      ),
    );

void main() {
  group('loyerError (obligatoire, numérique, > 0)', () {
    test('vide / espaces → obligatoire', () {
      expect(loyerError(null), isNotNull);
      expect(loyerError(''), isNotNull);
      expect(loyerError('   '), isNotNull);
    });
    test('non numérique → message de format', () {
      expect(loyerError('abc'), contains('montant'));
      expect(loyerError('12,3,4'), isNotNull);
    });
    test('zéro ou négatif → refusé', () {
      expect(loyerError('0'), contains('supérieur à 0'));
      expect(loyerError('0,00'), contains('supérieur à 0'));
      expect(loyerError('-5'), isNotNull);
    });
    test('montants valides (virgule ou point)', () {
      expect(loyerError('450'), isNull);
      expect(loyerError('450,50'), isNull);
      expect(loyerError('450.5'), isNull);
    });
  });

  group('surfaceError (facultative, mais numérique > 0 si saisie)', () {
    test('vide accepté', () {
      expect(surfaceError(null), isNull);
      expect(surfaceError(' '), isNull);
    });
    test('valeurs invalides', () {
      expect(surfaceError('x'), isNotNull);
      expect(surfaceError('0'), isNotNull);
    });
    test('valeurs valides', () {
      expect(surfaceError('12'), isNull);
      expect(surfaceError('12,5'), isNull);
    });
  });

  Future<void> pump(WidgetTester t, Future<List<dynamic>> Function() loader) async {
    t.view.physicalSize = const Size(1000, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreerChambrePage(immeublesLoader: () async => const []),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('aucun immeuble : état vide avec action « Ajouter un immeuble »',
      (t) async {
    await pump(t, () async => const []);
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text("Créez d'abord un immeuble"), findsOneWidget);
    expect(find.text('Ajouter un immeuble'), findsOneWidget);
  });

  testWidgets('échec du chargement : AppErrorState avec « Réessayer »',
      (t) async {
    t.view.physicalSize = const Size(1000, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var appels = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreerChambrePage(immeublesLoader: () async {
          appels++;
          if (appels == 1) throw Exception('connection');
          return const [];
        }),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byType(AppErrorState), findsOneWidget);
    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();
    expect(appels, 2);
    expect(find.byType(AppEmptyState), findsOneWidget);
  });

  group('F2 — durée du bail enregistrée = durée affichée', () {
    final meuble = ImmeublesModel(
      id: 1,
      name: 'Résidence Meublée',
      locationMeuble: true,
      dureeBailMois: 12,
    );
    final nonMeuble = ImmeublesModel(
      id: 2,
      name: 'Immeuble Nu',
      locationMeuble: false,
      dureeBailMois: 36,
    );
    final meubleSansDuree = ImmeublesModel(
      id: 3,
      name: 'Meublé Sans Durée',
      locationMeuble: true,
    );

    test('dureeBailInitiale : chambre > immeuble > minimum légal', () {
      ChambreModel ch(int? d) => ChambreModel(
          id: 1, immeubleId: 1, roomName: 'x', dureeBailMois: d);
      expect(dureeBailInitiale(chambre: ch(24), immeuble: meuble), '24');
      expect(dureeBailInitiale(chambre: null, immeuble: meuble), '12');
      expect(dureeBailInitiale(chambre: null, immeuble: nonMeuble), '36');
      expect(dureeBailInitiale(chambre: null, immeuble: meubleSansDuree), '12');
      expect(dureeBailInitiale(chambre: null, immeuble: null), '36');
    });

    Future<List<ChambreModel>> creer(
      WidgetTester t,
      ImmeublesModel choix,
    ) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final saved = <ChambreModel>[];
      await t.pumpWidget(_host(CreerChambrePage(
        immeublesLoader: () async => [meuble, nonMeuble, meubleSansDuree],
        saver: (c, {required isEditing}) async => saved.add(c),
      )));
      await t.pumpAndSettle();
      await t.tap(find.byType(FormBuilderDropdown<ImmeublesModel>));
      await t.pumpAndSettle();
      await t.tap(find.text(choix.name).last);
      await t.pumpAndSettle();
      await t.enterText(
          find.widgetWithText(TextField, 'Nom de la chambre'), 'Chambre test');
      await t.enterText(
          find.widgetWithText(TextField, 'Prix du loyer (€/mois)'), '450');
      await t.pump();
      await t.tap(find.text('Créer la chambre'));
      await t.pumpAndSettle();
      return saved;
    }

    testWidgets('immeuble meublé (12) → la chambre enregistre 12', (t) async {
      final saved = await creer(t, meuble);
      expect(saved, hasLength(1));
      expect(saved.single.dureeBailMois, 12);
      // Et c'est bien ce que le champ affiche.
      expect(find.widgetWithText(TextField, 'Durée du bail (mois)'),
          findsOneWidget);
    });

    testWidgets('immeuble non meublé (36) → 36', (t) async {
      final saved = await creer(t, nonMeuble);
      expect(saved.single.dureeBailMois, 36);
    });

    testWidgets('meublé SANS durée sur l\'immeuble → minimum légal 12',
        (t) async {
      final saved = await creer(t, meubleSansDuree);
      expect(saved.single.dureeBailMois, 12);
    });

    testWidgets('édition : la durée déjà enregistrée (24) est conservée',
        (t) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final saved = <ChambreModel>[];
      await t.pumpWidget(_host(CreerChambrePage(
        chambre: ChambreModel(
          id: 9,
          immeubleId: 1,
          roomName: 'Chambre existante',
          prixLoyer: 400,
          dureeBailMois: 24,
        ),
        immeublesLoader: () async => [meuble, nonMeuble],
        saver: (c, {required isEditing}) async => saved.add(c),
      )));
      await t.pumpAndSettle();
      await t.tap(find.text('Enregistrer les modifications'));
      await t.pumpAndSettle();
      expect(saved.single.dureeBailMois, 24);
    });
  });

  group('Enchaînement immeuble → chambre → inventaire (usabilité)', () {
    final a = ImmeublesModel(id: 11, name: 'Immeuble A', locationMeuble: true);
    final b = ImmeublesModel(id: 22, name: 'Immeuble B', locationMeuble: true);

    testWidgets("l'immeuble recommandé arrive pré-sélectionné", (t) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_host(CreerChambrePage(
        prefilledImmeubleId: 22,
        immeublesLoader: () async => [a, b],
        saver: (c, {required isEditing}) async {},
      )));
      await t.pumpAndSettle();
      // Le champ « Nom de la chambre » n'est plus verrouillé : l'immeuble B est
      // déjà choisi (affiché dans le sélecteur), sans clic.
      expect(find.text('Immeuble B'), findsWidgets);
      expect(find.text('Immeuble A'), findsNothing); // menu fermé : seul B s'affiche
      final nom = t.widget<TextField>(
        find.widgetWithText(TextField, 'Nom de la chambre'),
      );
      expect(nom.enabled, isNot(false));
    });

    testWidgets("l'action « Inventaire » transmet l'immeuble de la chambre créée",
        (t) async {
      t.view.physicalSize = const Size(1000, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final appels = <(int, int?)>[];
      await t.pumpWidget(_host(CreerChambrePage(
        prefilledImmeubleId: 22,
        immeublesLoader: () async => [a, b],
        saver: (c, {required isEditing}) async {},
        onOuvrirInventaire: (imm, ch) => appels.add((imm, ch)),
      )));
      await t.pumpAndSettle();
      await t.enterText(
          find.widgetWithText(TextField, 'Nom de la chambre'), 'Chambre test');
      await t.enterText(
          find.widgetWithText(TextField, 'Prix du loyer (€/mois)'), '450');
      await t.pump();
      await t.tap(find.text('Créer la chambre'));
      await t.pumpAndSettle();
      await t.tap(find.text('Inventaire'));
      await t.pump();
      expect(appels, [(22, null)]);
    });
  });
}
