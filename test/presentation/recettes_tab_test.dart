import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/factures_list_page.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

RecetteModel rec(int id,
        {String? notes,
        DateTime? echeance,
        String statut = 'a_recevoir',
        double? montantRecu,
        String locId = 'lucas',
        String locNom = 'Lucas Martin',
        int chambreId = 1,
        String chambre = 'Jardin'}) =>
    RecetteModel(
      id: id,
      ownerId: 'o',
      locataireId: locId,
      locataireNom: locNom,
      chambreId: chambreId,
      chambreNom: chambre,
      immeubleNom: 'Colocation',
      montant: 450,
      dateEcheance: echeance ?? DateTime(2026, 12, 1),
      statut: statut,
      notes: notes,
      montantRecu: montantRecu,
      createdAt: DateTime(2026, 11, 1),
    );

Future<void> pump(WidgetTester tester, List<RecetteModel> l, {double w = 1400}) async {
  tester.view.physicalSize = Size(w, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: RecettesTab(recettes: l, onAjouter: () {}, onRefresh: () async {}),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('menu ⋮ : « Prévenir » renommé sur une ligne déjà reçue', () {
    expect(notifyMenuLabel('recu'), 'Prévenir : document disponible');
    expect(notifyMenuLabel('a_recevoir'), 'Prévenir le locataire');
    expect(notifyMenuLabel('en_retard'), 'Prévenir le locataire');
  });

  setUpAll(() => initializeDateFormatting('fr_FR'));

  final data = [
    rec(2),
    rec(1, notes: 'Dépôt de garantie (caution)'),
    rec(3, echeance: DateTime(2027, 1, 1)),
    rec(4, locId: 'sofia', locNom: 'Sofia Bernard', chambreId: 2, chambre: 'Rez'),
  ];

  testWidgets('tableau : colonnes Échéance/Nature/Libellé, dépôt distinct du loyer, ordre croissant', (tester) async {
    await pump(tester, data);
    for (final h in ['Échéance', 'Nature', 'Libellé', 'Réception', 'Montant (€)']) {
      expect(find.text(h), findsOneWidget, reason: h);
    }
    expect(find.text('Dépôt de garantie'), findsOneWidget); // libellé
    expect(find.text('Loyer — décembre 2026'), findsNWidgets(2));
    expect(find.text('Dépôt'), findsOneWidget); // pastille
    // dépôt (id 1) avant les loyers du 01/12, janvier en dernier
    final y = [
      tester.getTopLeft(find.text('Dépôt de garantie')).dy,
      tester.getTopLeft(find.text('Loyer — décembre 2026').first).dy,
      tester.getTopLeft(find.text('Loyer — janvier 2027')).dy,
    ];
    expect(y[0] < y[1] && y[1] < y[2], isTrue);
  });

  testWidgets('cartes de synthèse nommées sans ambiguïté + dont dépôt', (tester) async {
    await pump(tester, data);
    expect(find.text('Total à recevoir (bail)'), findsOneWidget);
    expect(find.text('Échéance du mois'), findsOneWidget);
    expect(find.textContaining('dont dépôt'), findsOneWidget);
  });

  testWidgets('recherche sans résultat : cartes à 0 et état vide', (tester) async {
    await pump(tester, data);
    await tester.enterText(find.byType(TextField).first, 'zzz-inconnu');
    await tester.pumpAndSettle();
    expect(find.text('Aucune recette pour ces filtres.'), findsOneWidget);
    expect(find.textContaining('0,00'), findsWidgets);
    expect(find.textContaining('1 800'), findsNothing); // l'ancien total fixe ne subsiste pas
  });

  testWidgets('filtre locataire (liste réduite) + réinitialiser', (tester) async {
    await pump(tester, data);
    await tester.tap(find.byKey(const Key('filtre_locataire')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sofia Bernard').last);
    await tester.pumpAndSettle();
    expect(find.text('Loyer — décembre 2026'), findsOneWidget);
    expect(find.text('Dépôt de garantie'), findsNothing);
    await tester.tap(find.byKey(const Key('filtres_reset')));
    await tester.pumpAndSettle();
    expect(find.text('Dépôt de garantie'), findsOneWidget);
  });

  testWidgets('clic sur l\'en-tête Montant puis Échéance : tri sans perdre la recherche', (tester) async {
    await pump(tester, data);
    await tester.enterText(find.byType(TextField).first, 'lucas');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Échéance')); // déjà trié asc → desc
    await tester.pumpAndSettle();
    expect(find.text('Loyer — janvier 2027'), findsOneWidget);
    expect(find.text('Sofia Bernard'), findsNothing); // recherche conservée
    final yJan = tester.getTopLeft(find.text('Loyer — janvier 2027')).dy;
    final yDep = tester.getTopLeft(find.text('Dépôt de garantie')).dy;
    expect(yJan < yDep, isTrue);
  });

  testWidgets('paiement partiel : « Partiel » + reçu/reste', (tester) async {
    await pump(tester, [rec(1, montantRecu: 200)]);
    expect(find.text('Partiel'), findsOneWidget);
    expect(find.byKey(const Key('montant_partiel')), findsOneWidget);
    expect(find.textContaining('reste 250,00'), findsOneWidget);
  });

  testWidgets('< 900 px : cartes (pas de tableau) + sélecteur de tri', (tester) async {
    await pump(tester, data, w: 600);
    expect(find.byType(DataTable), findsNothing);
    expect(find.byKey(const Key('tri_cartes')), findsOneWidget);
    expect(find.text('Dépôt de garantie'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trier par bien en tableau puis passer en cartes ne plante pas', (tester) async {
    await pump(tester, data);
    await tester.tap(find.text('Bien'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(600, 1000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('tri_cartes')), findsOneWidget);
  });

  testWidgets('aucune recette : phrase pédagogique exacte', (tester) async {
    await pump(tester, const []);
    expect(find.byKey(const Key('recettes_empty_hint')), findsOneWidget);
    expect(
        find.text(
            'Les échéances apparaissent quand le locataire et vous avez signé le bail (dépôt de garantie + loyers).'),
        findsOneWidget);
  });
}
