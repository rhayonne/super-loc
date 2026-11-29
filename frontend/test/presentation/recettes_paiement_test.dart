import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/widgets/recette_paiement_dialog.dart';
import 'package:habitafrance/presentation/widgets/recette_selection.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

RecetteModel rec({
  required int id,
  String? notes,
  String sens = 'recevoir',
  String statut = 'a_recevoir',
  double montant = 450,
  DateTime? echeance,
  double? montantRecu,
  String? locId = 'lucas',
  String? locNom = 'Lucas Martin',
  int? chambreId = 1,
  String? chambreNom = 'Jardin',
  DateTime? datePaiement,
}) =>
    RecetteModel(
      id: id,
      ownerId: 'o',
      locataireId: locId,
      chambreId: chambreId,
      immeubleNom: 'Colocation',
      chambreNom: chambreNom,
      locataireNom: locNom,
      montant: montant,
      dateEcheance: echeance ?? DateTime(2026, 12, 1),
      datePaiement: datePaiement,
      statut: statut,
      sens: sens,
      notes: notes,
      montantRecu: montantRecu,
      createdAt: DateTime(2026, 11, 1),
    );

const depotNote = 'Dépôt de garantie (caution)';

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('tri', () {
    test('défaut : date croissante, dépôt AVANT loyer, même si l\'id du loyer est plus petit', () {
      final l = rec(id: 1); // loyer 01/12
      final d = rec(id: 9, notes: depotNote); // dépôt 01/12 (id plus grand)
      final jan = rec(id: 2, echeance: DateTime(2027, 1, 1));
      final oct = rec(id: 3, echeance: DateTime(2027, 10, 1));
      final out = sortRecettes([oct, jan, l, d]);
      expect(out.map((r) => r.id), [9, 1, 2, 3]);
    });

    test('décroissant sur la date : le tie-break reste dépôt avant loyer', () {
      final l = rec(id: 1);
      final d = rec(id: 9, notes: depotNote);
      final jan = rec(id: 2, echeance: DateTime(2027, 1, 1));
      final out = sortRecettes([l, d, jan], ascending: false);
      expect(out.map((r) => r.id), [2, 9, 1]);
    });

    test('par montant, par nature, par statut', () {
      final a = rec(id: 1, montant: 300);
      final b = rec(id: 2, montant: 450, notes: depotNote);
      final c = rec(id: 3, montant: 100, statut: 'en_retard');
      expect(
          sortRecettes([a, b, c], field: RecetteSortField.montant)
              .map((r) => r.id),
          [3, 1, 2]);
      expect(
          sortRecettes([a, b, c], field: RecetteSortField.nature)
              .map((r) => r.id),
          [2, 1, 3]);
      expect(
          sortRecettes([a, b, c], field: RecetteSortField.statut)
              .map((r) => r.id),
          // retard d'abord ; à égalité (a, b) : le dépôt (b) avant le loyer (a)
          [3, 2, 1]);
    });

    test('par paiement : non payé en dernier', () {
      final a = rec(id: 1);
      final b = rec(id: 2, statut: 'recu', datePaiement: DateTime(2026, 11, 15));
      expect(
          sortRecettes([a, b], field: RecetteSortField.paiement)
              .map((r) => r.id),
          [2, 1]);
    });

    test('ne modifie pas la liste d\'origine', () {
      final src = [rec(id: 2, echeance: DateTime(2027, 1, 1)), rec(id: 1)];
      sortRecettes(src);
      expect(src.first.id, 2);
    });
  });

  group('sélection', () {
    final today = DateTime(2026, 11, 16);
    final all = [
      rec(id: 1, notes: depotNote),
      rec(id: 2),
      rec(id: 3, echeance: DateTime(2027, 1, 1)),
      rec(
          id: 4,
          locId: 'sofia',
          locNom: 'Sofia Bernard',
          chambreId: 2,
          chambreNom: 'Rez',
          echeance: DateTime(2026, 11, 1)),
    ];

    test('recherche : texte « jardin », nature, libellé', () {
      expect(const RecetteFilter(query: 'jardin').apply(all, today).length, 3);
      expect(const RecetteFilter(query: 'dépôt').apply(all, today).map((r) => r.id), [1]);
      expect(const RecetteFilter(query: 'loyer — janvier').apply(all, today).map((r) => r.id), [3]);
    });

    test('locataire / chambre / période', () {
      expect(const RecetteFilter(locataireId: 'sofia').apply(all, today).map((r) => r.id), [4]);
      expect(const RecetteFilter(chambreId: 1).apply(all, today).length, 3);
      expect(const RecetteFilter(periode: RecettePeriode.ceMois).apply(all, today).map((r) => r.id), [4]);
      expect(const RecetteFilter(periode: RecettePeriode.aVenir).apply(all, today).length, 3);
      expect(const RecetteFilter(periode: RecettePeriode.echues).apply(all, today).map((r) => r.id), [4]);
    });

    test('la sélection ignore le statut, apply() l\'applique', () {
      final mixed = [rec(id: 1), rec(id: 2, statut: 'recu')];
      const f = RecetteFilter(statut: 'recu');
      expect(f.selection(mixed, today).length, 2);
      expect(f.apply(mixed, today).map((r) => r.id), [2]);
    });

    test('copyWith peut remettre à null', () {
      final f = const RecetteFilter(locataireId: 'x', statut: 'recu')
          .copyWith(locataireId: null, statut: null);
      expect(f.locataireId, isNull);
      expect(f.statut, isNull);
      expect(f.isActive, isFalse);
    });

    test('options locataire / chambre', () {
      expect(locataireOptions(all).map((o) => o.label), ['Lucas Martin', 'Sofia Bernard']);
      expect(chambreOptions(all).map((o) => o.id), [1, 2]);
    });
  });

  group('totaux (sur la sélection filtrée)', () {
    final today = DateTime(2026, 11, 16);
    final all = [
      rec(id: 1, notes: depotNote, montant: 450), // dépôt à recevoir 01/12
      rec(id: 2, montant: 450), // loyer déc
      rec(id: 3, montant: 450, echeance: DateTime(2027, 1, 1)),
      rec(id: 4, montant: 450, echeance: DateTime(2026, 11, 1), statut: 'en_retard'),
      rec(id: 5, montant: 450, echeance: DateTime(2026, 11, 1), statut: 'recu'),
      rec(id: 6, montant: 450, echeance: DateTime(2026, 11, 1), montantRecu: 200),
      rec(id: 7, montant: 450, sens: 'payer'),
    ];

    test('cartes : à recevoir (dont dépôt), mois, reçu (acomptes inclus), retard, à payer', () {
      final t = computeRecetteTotals(all, today);
      // à recevoir : 1,2,3 (450 chacun) + 6 (solde 250)
      expect(t.aRecevoir, 450 * 3 + 250);
      expect(t.aRecevoirCount, 4);
      expect(t.aRecevoirDepot, 450);
      // mois courant (novembre) non soldé : 4 (retard, 450) + 6 (solde 250)
      expect(t.echeanceMois, 700);
      expect(t.echeanceMoisCount, 2);
      // reçu : 5 (soldé historique, 450) + 6 (acompte 200)
      expect(t.recu, 650);
      expect(t.recuCount, 2);
      expect(t.enRetard, 450);
      expect(t.aPayer, 450);
    });

    test('filtre « Jardin » vide → toutes les cartes à 0 (bug E2E)', () {
      final sel = const RecetteFilter(query: 'jardin-inexistant').selection(all, today);
      final t = computeRecetteTotals(sel, today);
      expect(t.aRecevoir, 0);
      expect(t.recu, 0);
      expect(t.enRetard, 0);
    });

    test('un autre locataire ne pollue pas les totaux', () {
      final mix = [
        rec(id: 1),
        rec(id: 2, locId: 'sofia', locNom: 'Sofia', montant: 420),
      ];
      final sel = const RecetteFilter(locataireId: 'sofia').selection(mix, today);
      expect(computeRecetteTotals(sel, today).aRecevoir, 420);
    });
  });

  group('parseMontant / validatePaiement / computePaiementUpdate', () {
    final today = DateTime(2026, 11, 16);
    final r = rec(id: 1, notes: depotNote);

    test('parseMontant', () {
      expect(parseMontant('450'), 450);
      expect(parseMontant('450,5'), 450.5);
      expect(parseMontant('1 234,56'), 1234.56);
      expect(parseMontant('450.00 €'), 450);
      expect(parseMontant(''), isNull);
      expect(parseMontant('abc'), isNull);
      expect(parseMontant('4,505'), isNull);
    });

    PaiementValidation v({String montant = '450,00', DateTime? date, String? mode = 'virement', RecetteModel? recette}) =>
        validatePaiement(
          recette: recette ?? r,
          montantText: montant,
          date: date ?? today,
          mode: mode,
          today: today,
        );

    test('cas nominal valide', () {
      expect(v().isValid, isTrue);
    });
    test('mode obligatoire', () {
      expect(v(mode: null).modeError, isNotNull);
      expect(v(mode: 'bitcoin').modeError, isNotNull);
    });
    test('montant : > 0, lisible, ≤ solde', () {
      expect(v(montant: '0').montantError, isNotNull);
      expect(v(montant: 'x').montantError, isNotNull);
      expect(v(montant: '450,01').montantError, contains('dépasse'));
      expect(v(montant: '450').montantError, isNull);
    });
    test('montant < dû : valide + info paiement partiel', () {
      final x = v(montant: '200');
      expect(x.isValid, isTrue);
      expect(x.partielInfo, contains('250,00'));
    });
    test('date : antérieure à l\'échéance = avertissement non bloquant', () {
      final x = v(date: DateTime(2026, 11, 15));
      expect(x.dateWarning, isNotNull);
      expect(x.isValid, isTrue);
    });
    test('date : future = bloquant, null = bloquant', () {
      expect(v(date: DateTime(2026, 11, 17)).dateError, isNotNull);
      expect(
          validatePaiement(
                  recette: r, montantText: '450', date: null, mode: 'cheque', today: today)
              .dateError,
          isNotNull);
    });
    test('2e paiement : le solde (pas le montant) est la borne', () {
      final apresAcompte = rec(id: 1, montantRecu: 200);
      expect(v(montant: '250', recette: apresAcompte).isValid, isTrue);
      expect(v(montant: '251', recette: apresAcompte).montantError, isNotNull);
    });

    test('computePaiementUpdate : paiement complet → recu', () {
      final u = computePaiementUpdate(
          r, PaiementInput(date: today, mode: 'virement', montant: 450));
      expect(u.solde, isTrue);
      expect(u.statut, 'recu');
      expect(u.montantRecuTotal, 450);
    });
    test('computePaiementUpdate : partiel → statut inchangé, cumul', () {
      final u = computePaiementUpdate(
          r, PaiementInput(date: today, mode: 'cheque', montant: 200));
      expect(u.solde, isFalse);
      expect(u.statut, 'a_recevoir');
      expect(u.montantRecuTotal, 200);
      final late = rec(id: 2, statut: 'en_retard', montantRecu: 100);
      final u2 = computePaiementUpdate(
          late, PaiementInput(date: today, mode: 'cheque', montant: 100));
      expect(u2.statut, 'en_retard');
      expect(u2.montantRecuTotal, 200);
      final u3 = computePaiementUpdate(
          late, PaiementInput(date: today, mode: 'cheque', montant: 350));
      expect(u3.statut, 'recu');
      expect(u3.montantRecuTotal, 450);
    });
    test('montant non arrondi (prorata) : soldé au centime près', () {
      final p = rec(id: 3, montant: 233.3333);
      final u = computePaiementUpdate(
          p, PaiementInput(date: today, mode: 'virement', montant: 233.33));
      expect(u.solde, isTrue);
    });
  });

  group('dialogue « Marquer reçu »', () {
    final now = DateTime(2026, 11, 16);

    Future<void> ouvrir(
      WidgetTester tester,
      RecetteModel r,
      void Function(PaiementInput?) onResult, {
      DateTime? today,
      RecetteDatePicker? pick,
    }) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => ElevatedButton(
              onPressed: () async => onResult(await showRecettePaiementDialog(
                  c, r, now: today ?? now, pickDate: pick)),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('pré-remplit le montant dû + la date du jour, rappelle la ligne', (tester) async {
      await ouvrir(tester, rec(id: 1, notes: depotNote), (_) {});
      expect(find.text('Marquer reçu'), findsOneWidget);
      expect(find.text('Dépôt de garantie'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('paiement_montant'))).controller!.text, '450,00');
      expect(find.text('16/11/2026'), findsOneWidget);
    });

    testWidgets('avertit (sans bloquer) si la date précède l\'échéance', (tester) async {
      await ouvrir(tester, rec(id: 1), (_) {});
      // 16/11 < échéance 01/12
      expect(find.byKey(const Key('paiement_date_warning')), findsOneWidget);
    });

    testWidgets('pas d\'avertissement si la date suit l\'échéance', (tester) async {
      await ouvrir(tester, rec(id: 1), (_) {}, today: DateTime(2026, 12, 10));
      expect(find.byKey(const Key('paiement_date_warning')), findsNothing);
    });

    testWidgets('sans mode : message d\'erreur et le dialogue reste ouvert', (tester) async {
      PaiementInput? res;
      var called = false;
      await ouvrir(tester, rec(id: 1), (v) {
        res = v;
        called = true;
      });
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paiement_mode_error')), findsOneWidget);
      expect(find.text('Marquer reçu'), findsOneWidget);
      expect(called, isFalse);
      expect(res, isNull);
    });

    testWidgets('mode + montant par défaut → renvoie la saisie', (tester) async {
      PaiementInput? res;
      await ouvrir(tester, rec(id: 1), (v) => res = v);
      await tester.tap(find.byKey(const Key('mode_cheque')));
      await tester.pump();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(res, isNotNull);
      expect(res!.mode, 'cheque');
      expect(res!.montant, 450);
      expect(res!.date, DateTime(2026, 11, 16));
    });

    testWidgets('montant inférieur → info partielle + saisie renvoyée', (tester) async {
      PaiementInput? res;
      await ouvrir(tester, rec(id: 1), (v) => res = v);
      await tester.enterText(find.byKey(const Key('paiement_montant')), '200');
      await tester.pump();
      expect(find.byKey(const Key('paiement_partiel_info')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mode_virement')));
      await tester.pump();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(res!.montant, 200);
    });

    testWidgets('montant supérieur au dû → erreur, pas de fermeture', (tester) async {
      var called = false;
      await ouvrir(tester, rec(id: 1), (_) => called = true);
      await tester.enterText(find.byKey(const Key('paiement_montant')), '500');
      await tester.tap(find.byKey(const Key('mode_virement')));
      await tester.pump();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('dépasse le solde'), findsOneWidget);
      expect(called, isFalse);
    });

    testWidgets('date choisie via le sélecteur injecté', (tester) async {
      PaiementInput? res;
      await ouvrir(tester, rec(id: 1), (v) => res = v,
          pick: (c, initial, first, last) async => DateTime(2026, 11, 10));
      await tester.tap(find.byKey(const Key('paiement_date')));
      await tester.pumpAndSettle();
      expect(find.text('10/11/2026'), findsOneWidget);
      await tester.tap(find.byKey(const Key('mode_especes')));
      await tester.pump();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(res!.date, DateTime(2026, 11, 10));
      expect(res!.mode, 'especes');
    });

    testWidgets('Annuler ferme sans résultat', (tester) async {
      var called = false;
      PaiementInput? res;
      await ouvrir(tester, rec(id: 1), (v) {
        called = true;
        res = v;
      });
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(called, isTrue);
      expect(res, isNull);
    });

    testWidgets('champs avec libellé intégré (labelText) : date, montant, date annoncée comme bouton', (tester) async {
      final h = tester.ensureSemantics();
      await ouvrir(tester, rec(id: 1), (_) {});
      InputDecoration deco(Finder f) => tester.widget<InputDecorator>(f).decoration;
      expect(deco(find.descendant(of: find.byKey(const Key('paiement_date')), matching: find.byType(InputDecorator))).labelText, 'Date de réception');
      expect(tester.widget<TextField>(find.byKey(const Key('paiement_montant'))).decoration!.labelText, 'Montant reçu (€)');
      expect(find.bySemanticsLabel('Date de réception'), findsOneWidget);
      h.dispose();
    });

    testWidgets('remboursement : libellés « payé »', (tester) async {
      await ouvrir(tester, rec(id: 1, sens: 'payer'), (_) {});
      expect(find.text('Marquer payé'), findsOneWidget);
      expect(find.text('Date de paiement'), findsOneWidget);
    });
  });
}
