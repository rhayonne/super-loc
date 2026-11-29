import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/factures_list_page.dart';
import 'package:habitafrance/presentation/finances/finances_summary.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

RecetteModel rec(
  int id,
  DateTime echeance, {
  double montant = 450,
  String statut = 'a_recevoir',
  String? notes,
  String sens = 'recevoir',
  double? montantRecu,
  DateTime? paiement,
}) =>
    RecetteModel(
      id: id,
      ownerId: 'o',
      locataireId: 'l',
      montant: montant,
      dateEcheance: echeance,
      statut: statut,
      sens: sens,
      notes: notes,
      montantRecu: montantRecu,
      datePaiement: paiement,
      createdAt: DateTime(2026, 11, 1),
    );

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));
  final today = DateTime(2026, 11, 16);

  group('FinancesSummary.compute', () {
    test('cas E2E : dépôt 450 € dû le 01/12 → prochaines échéances (30 j), dont dépôt', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 12, 1), notes: 'Dépôt de garantie (caution)'),
        rec(2, DateTime(2026, 12, 1)),
        rec(3, DateTime(2027, 1, 1)),
      ], today: today);
      expect(s.prochaines, 900);
      expect(s.prochainesCount, 2);
      expect(s.prochainesDepot, 450);
      expect(s.total, 1350);
      expect(s.totalCount, 3);
      expect(s.totalDepot, 450);
      expect(s.enRetard, 0);
      expect(s.recuCeMois, 0);
    });

    test('fenêtre de 30 jours : bornes incluses, au-delà exclu', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 11, 16)), // aujourd'hui → dedans
        rec(2, DateTime(2026, 12, 16)), // +30 j → dedans
        rec(3, DateTime(2026, 12, 17)), // +31 j → dehors
      ], today: today);
      expect(s.prochainesCount, 2);
      expect(s.total, 1350);
      expect(s.horizon, DateTime(2026, 12, 16));
    });

    test('retard : échéance passée ou statut en_retard ; jamais compté deux fois', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 11, 1)), // échue, statut a_recevoir
        rec(2, DateTime(2026, 12, 1), statut: 'en_retard'), // marquée à la main
        rec(3, DateTime(2026, 12, 5)),
      ], today: today);
      expect(s.enRetard, 900);
      expect(s.enRetardCount, 2);
      expect(s.prochaines, 450);
      expect(s.prochainesCount, 1);
      expect(s.total, 1350);
    });

    test('acompte : seul le solde compte (à recevoir, retard, total)', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 11, 1), montantRecu: 200, paiement: DateTime(2026, 11, 10)),
        rec(2, DateTime(2026, 12, 1), montantRecu: 100, paiement: DateTime(2026, 11, 12)),
      ], today: today);
      expect(s.enRetard, 250);
      expect(s.prochaines, 350);
      expect(s.total, 600);
      expect(s.recuCeMois, 300); // 200 + 100 encaissés en novembre
      expect(s.recuCeMoisCount, 2);
    });

    test('reçu ce mois-ci : ligne soldée, date de paiement dans le mois', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 11, 1), statut: 'recu', paiement: DateTime(2026, 11, 3)),
        rec(2, DateTime(2026, 10, 1), statut: 'recu', paiement: DateTime(2026, 10, 30)),
        rec(3, DateTime(2026, 11, 1), statut: 'recu', montantRecu: 450, paiement: DateTime(2026, 11, 20)),
      ], today: today);
      expect(s.recuCeMois, 900);
      expect(s.recuCeMoisCount, 2);
      expect(s.total, 0);
      expect(s.enRetard, 0);
    });

    test('remboursements : à part, jamais dans les totaux à recevoir', () {
      final s = FinancesSummary.compute([
        rec(1, DateTime(2026, 12, 1), sens: 'payer', notes: 'Remboursement de la caution'),
        rec(2, DateTime(2026, 12, 1), sens: 'payer', statut: 'recu', paiement: DateTime(2026, 11, 2)),
      ], today: today);
      expect(s.aPayer, 450);
      expect(s.aPayerCount, 1);
      expect(s.total, 0);
      expect(s.recuCeMois, 0);
    });

    test('liste vide → tout à 0', () {
      final s = FinancesSummary.compute(const [], today: today);
      expect([s.prochaines, s.total, s.enRetard, s.recuCeMois, s.aPayer], everyElement(0));
    });

    test('passage d\'année (décembre → janvier)', () {
      final s = FinancesSummary.compute([rec(1, DateTime(2027, 1, 5))],
          today: DateTime(2026, 12, 20));
      expect(s.prochainesCount, 1);
    });
  });

  Future<void> pump(WidgetTester tester, List<RecetteModel> l, {double w = 1000}) async {
    tester.view.physicalSize = Size(w, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FinancesVisionGenerale(recettes: l, today: today)),
    ));
    await tester.pumpAndSettle();
  }

  group('widget FinancesVisionGenerale', () {
    testWidgets('liste vide : les 4 cartes sont là, à 0 €, avec leur aide', (tester) async {
      await pump(tester, const []);
      for (final k in ['carte_prochaines', 'carte_total', 'carte_retard', 'carte_recu']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.textContaining('0,00'), findsNWidgets(4));
      expect(find.textContaining('Aucun retard'), findsOneWidget);
      expect(find.byKey(const Key('vue_generale_vide')), findsOneWidget);
      expect(find.byKey(const Key('carte_a_payer')), findsNothing);
    });

    testWidgets('libellé complet (pas de troncature) même en largeur étroite', (tester) async {
      await pump(tester, const [], w: 320);
      final t = tester.widget<Text>(find.text('Prochaines échéances (30 jours)'));
      expect(t.overflow, isNull);
      expect(t.maxLines, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('acompte : le solde (250) est affiché, pas le montant (450)', (tester) async {
      await pump(tester, [
        rec(1, DateTime(2026, 12, 1), notes: 'Dépôt de garantie (caution)', montantRecu: 200, paiement: DateTime(2026, 11, 10)),
      ]);
      final carte = find.byKey(const Key('carte_prochaines'));
      expect(find.descendant(of: carte, matching: find.textContaining('250,00')), findsNWidgets(2));
      expect(find.descendant(of: carte, matching: find.textContaining('450,00')), findsNothing);
      expect(find.descendant(of: carte, matching: find.textContaining('dont dépôt de garantie 250,00')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('carte_recu')), matching: find.textContaining('200,00')), findsOneWidget);
    });

    testWidgets('remboursement dû → 5e carte « À payer (remboursements) » non tronquée', (tester) async {
      await pump(tester, [
        rec(1, DateTime(2027, 6, 1), sens: 'payer', notes: 'Remboursement de la caution'),
      ]);
      expect(find.byKey(const Key('carte_a_payer')), findsOneWidget);
      expect(find.text('À payer (remboursements)'), findsOneWidget);
    });
  });
}
