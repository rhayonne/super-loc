import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/widgets/locataire_recettes_view.dart';
import 'package:habitafrance/presentation/widgets/recette_row_widgets.dart';
import 'package:habitafrance/presentation/widgets/recette_selection.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

RecetteModel rec({
  required int id,
  String? notes,
  String sens = 'recevoir',
  String statut = 'a_recevoir',
  double montant = 400,
  required DateTime echeance,
  double? montantRecu,
  DateTime? datePaiement,
}) => RecetteModel(
  id: id,
  ownerId: 'o',
  locataireId: 'lucas',
  chambreId: 1,
  immeubleNom: 'Colocation',
  chambreNom: 'Jardin',
  locataireNom: 'Lucas Martin',
  montant: montant,
  dateEcheance: echeance,
  datePaiement: datePaiement,
  statut: statut,
  sens: sens,
  notes: notes,
  montantRecu: montantRecu,
  createdAt: DateTime(2026, 11, 1),
);

final _eur = NumberFormat.currency(
  locale: 'fr_FR',
  symbol: '€',
  decimalDigits: 2,
);
String eur(num v) => _eur.format(v);

/// Scénario du ticket W4-15 : dépôt 400 € avec acompte 150 €, 1er loyer 400 €
/// payé (même jour), puis 11 loyers futurs de 400 €.
List<RecetteModel> scenario() => [
  // Volontairement dans le désordre : la vue doit trier elle-même.
  for (var m = 1; m <= 11; m++)
    rec(id: 100 + m, echeance: DateTime(2027, m, 1)),
  rec(
    id: 2,
    echeance: DateTime(2026, 12, 1),
    statut: 'recu',
    montantRecu: 400,
    datePaiement: DateTime(2026, 12, 2),
  ),
  rec(
    id: 1,
    notes: 'Dépôt de garantie (caution)',
    echeance: DateTime(2026, 12, 1),
    montantRecu: 150,
    datePaiement: DateTime(2026, 12, 3),
  ),
];

Future<void> pump(
  WidgetTester tester,
  List<RecetteModel> l, {
  double w = 1400,
}) async {
  tester.view.physicalSize = Size(w, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LocataireRecettesView(
          recettes: l,
          payCardBuilder: () => const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  testWidgets(
    'carte « Comment payer ? » haute : hauteur intrinsèque, dernière ligne '
    'atteignable (plus de plafond à 300 px)',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const derniere = 'Le dépôt de garantie est à verser au plus tard le X';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocataireRecettesView(
              recettes: scenario(),
              payCardBuilder: () => const SizedBox(
                key: ValueKey('pay-card'),
                height: 520, // > 300 : l'ancien plafond la tronquait
                child: ColoredBox(
                  color: Colors.white,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(derniere),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Aucun plafond de hauteur (l'ancien ConstrainedBox à 300 px coupait la
      // dernière ligne, sans indice de défilement) : la carte garde ses 520 px.
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('pay-card')),
          matching: find.byWidgetPredicate(
            (w) => w is ConstrainedBox && w.constraints.maxHeight == 300,
          ),
        ),
        findsNothing,
      );
      expect(tester.getSize(find.byKey(const ValueKey('pay-card'))).height, 520);
      // Et la page défile pour atteindre la suite (cartes de synthèse).
      await tester.drag(
        find.byKey(const ValueKey('pay-card')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(find.text('À payer'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  group('computeLocataireRecetteTotals (par solde)', () {
    test('acompte 150 sur dépôt 400 + loyer payé + 11 loyers futurs', () {
      final t = computeLocataireRecetteTotals(scenario());
      expect(t.aPayer, 4650); // 250 (solde dépôt) + 11 × 400
      expect(t.paye, 550); // 150 (acompte) + 400 (loyer soldé)
      expect(t.enRetard, 0);
      expect(t.aRecevoir, 0);
    });

    test('acompte sur une ligne en retard : solde en retard, acompte payé', () {
      final t = computeLocataireRecetteTotals([
        rec(
          id: 1,
          echeance: DateTime(2026, 12, 1),
          statut: 'en_retard',
          montantRecu: 100,
        ),
      ]);
      expect(t.enRetard, 300);
      expect(t.paye, 100);
      expect(t.aPayer, 0);
    });

    test(
      'remboursement (sens=payer) : « à recevoir » par solde, hors Payé',
      () {
        final t = computeLocataireRecetteTotals([
          rec(
            id: 1,
            sens: 'payer',
            notes: 'Remboursement de la caution (fin de bail)',
            echeance: DateTime(2027, 1, 1),
            montantRecu: 100,
          ),
          rec(
            id: 2,
            sens: 'payer',
            statut: 'recu',
            echeance: DateTime(2027, 1, 2),
          ),
        ]);
        expect(t.aRecevoir, 300);
        expect(t.paye, 0);
        expect(t.aPayer, 0);
      },
    );

    test('filtre « Payé » liste aussi les lignes à acompte', () {
      final l = scenario();
      expect(
        l.where((r) => locataireRecetteMatchesChip(r, 'recu')).map((r) => r.id),
        unorderedEquals([1, 2]),
      );
      expect(
        l.where((r) => locataireRecetteMatchesChip(r, 'a_payer')).length,
        12,
      ); // dépôt (partiel) + 11 loyers
    });
  });

  group('pastille de statut', () {
    final depot = rec(
      id: 1,
      notes: 'Dépôt de garantie',
      echeance: DateTime(2026, 12, 1),
      montantRecu: 150,
    );

    test('Partiel pour les deux points de vue', () {
      expect(
        recetteStatutStyle(depot, RecettePointDeVue.locataire).$1,
        'Partiel',
      );
      expect(
        recetteStatutStyle(depot, RecettePointDeVue.proprietaire).$1,
        'Partiel',
      );
    });

    test('libellés inversés selon le point de vue', () {
      final loyer = rec(id: 2, echeance: DateTime(2027, 1, 1));
      final rembo = rec(id: 3, sens: 'payer', echeance: DateTime(2027, 1, 1));
      expect(
        recetteStatutStyle(loyer, RecettePointDeVue.locataire).$1,
        'À payer',
      );
      expect(
        recetteStatutStyle(loyer, RecettePointDeVue.proprietaire).$1,
        'À recevoir',
      );
      expect(
        recetteStatutStyle(rembo, RecettePointDeVue.locataire).$1,
        'À recevoir',
      );
      expect(
        recetteStatutStyle(rembo, RecettePointDeVue.proprietaire).$1,
        'À payer',
      );
      final paye = loyer.copyWith(statut: 'recu');
      expect(recetteStatutStyle(paye, RecettePointDeVue.locataire).$1, 'Payé');
    });
  });

  testWidgets('tableau (≥ 900 px) : cartes par solde, Partiel, Nature, ordre', (
    tester,
  ) async {
    await pump(tester, scenario());

    // Cartes : 4 650 € à payer / 550 € payé (et non 4 800 / 400).
    expect(find.text(eur(4650)), findsOneWidget);
    expect(find.text(eur(550)), findsOneWidget);
    expect(find.text(eur(4800)), findsNothing);

    // En-têtes : Nature + Libellé.
    for (final h in ['Échéance', 'Nature', 'Libellé', 'Montant (€)']) {
      expect(find.text(h), findsOneWidget, reason: h);
    }

    // Dépôt vs loyer du même jour : distincts (pastille Nature + libellé).
    expect(find.text('Dépôt'), findsOneWidget);
    expect(find.text('Loyer'), findsNWidgets(12));
    expect(find.text('Dépôt de garantie'), findsOneWidget);
    expect(find.text('Loyer — décembre 2026'), findsOneWidget);

    // Acompte : badge Partiel + « reçu X · reste Y » ; pas d'« À payer » sur
    // la ligne du dépôt (1 Partiel ; « À payer » = 11 pastilles de loyers
    // futurs + le libellé de la carte de synthèse ; « Payé » = 1 pastille
    // + la carte).
    expect(find.text('Partiel'), findsOneWidget);
    expect(find.text('À payer'), findsNWidgets(12));
    expect(find.text('Payé'), findsNWidgets(2));
    expect(find.byKey(const Key('montant_partiel')), findsOneWidget);
    expect(find.text('reçu ${eur(150)} · reste ${eur(250)}'), findsOneWidget);

    // Ordre : échéance croissante, dépôt avant le loyer du même jour.
    final yDepot = tester.getTopLeft(find.text('Dépôt de garantie')).dy;
    final yLoyer = tester.getTopLeft(find.text('Loyer — décembre 2026')).dy;
    final yJanv = tester.getTopLeft(find.text('Loyer — janvier 2027')).dy;
    final yNov = tester.getTopLeft(find.text('Loyer — novembre 2027')).dy;
    expect(yDepot, lessThan(yLoyer));
    expect(yLoyer, lessThan(yJanv));
    expect(yJanv, lessThan(yNov));
  });

  testWidgets('cartes (< 900 px) : mêmes garanties', (tester) async {
    await pump(tester, scenario(), w: 600);

    expect(find.byType(DataTable), findsNothing);
    expect(find.byType(RecetteCard), findsWidgets);

    expect(find.text(eur(4650)), findsOneWidget);
    expect(find.text(eur(550)), findsOneWidget);

    expect(find.text('Dépôt'), findsOneWidget);
    expect(find.text('Partiel'), findsOneWidget);
    expect(find.text('reçu ${eur(150)} · reste ${eur(250)}'), findsOneWidget);
    // Le locataire ne voit pas son propre nom sur ses lignes.
    expect(find.textContaining('Lucas Martin'), findsNothing);

    final yDepot = tester.getTopLeft(find.text('Dépôt de garantie')).dy;
    final yLoyer = tester.getTopLeft(find.text('Loyer — décembre 2026')).dy;
    expect(yDepot, lessThan(yLoyer));
  });

  testWidgets('filtre « Payé » : dépôt à acompte + loyer soldé', (
    tester,
  ) async {
    await pump(tester, scenario());
    await tester.tap(find.text('Payé').first); // carte (le badge arrive après)
    await tester.pumpAndSettle();
    expect(find.text('Dépôt de garantie'), findsOneWidget);
    expect(find.text('Loyer — décembre 2026'), findsOneWidget);
    expect(find.text('Loyer — janvier 2027'), findsNothing);
  });
}
