import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/finances_summary.dart';
import 'package:habitafrance/presentation/widgets/inviter_locataire_dialog.dart';
import 'package:habitafrance/presentation/widgets/owner_finance_cards.dart';
import 'package:habitafrance/presentation/widgets/partial_load_banner.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

RecetteModel _rec(
  int id,
  DateTime echeance, {
  double montant = 450,
  String statut = 'a_recevoir',
  String sens = 'recevoir',
  double? montantRecu,
}) => RecetteModel(
  id: id,
  ownerId: 'o',
  locataireId: 'l',
  montant: montant,
  dateEcheance: echeance,
  statut: statut,
  sens: sens,
  montantRecu: montantRecu,
  createdAt: DateTime(2026, 11, 1),
);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));
  final today = DateTime(2026, 11, 16);

  group('aRecevoirCeMois', () {
    test('ne compte que le solde du mois en cours, hors retard et hors remboursement', () {
      final r = aRecevoirCeMois([
        _rec(1, DateTime(2026, 11, 20)), // dans le mois → compte
        _rec(2, DateTime(2026, 11, 30), montantRecu: 200), // solde 250
        _rec(3, DateTime(2026, 11, 10)), // échue → « En retard », pas ici
        _rec(4, DateTime(2026, 12, 1)), // mois suivant
        _rec(5, DateTime(2026, 11, 25), sens: 'payer'), // remboursement
        _rec(6, DateTime(2026, 11, 25), statut: 'recu', montantRecu: 450),
        _rec(
          7,
          DateTime(2026, 11, 28),
          statut: 'en_retard',
        ), // marquée en retard
      ], today: today);
      expect(r.montant, 700);
      expect(r.count, 2);
    });

    test('aujourd\'hui est inclus ; liste vide → 0', () {
      expect(aRecevoirCeMois([_rec(1, today)], today: today).count, 1);
      expect(aRecevoirCeMois(const [], today: today), (montant: 0.0, count: 0));
    });
  });

  group('OwnerFinanceCards', () {
    Future<void> pump(
      WidgetTester tester,
      List<RecetteModel> l, {
      VoidCallback? onVoir,
      double w = 800,
    }) async {
      tester.view.physicalSize = Size(w, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OwnerFinanceCards(
              recettes: l,
              onVoirRecettes: onVoir,
              today: today,
            ),
          ),
        ),
      );
    }

    testWidgets('sans échéance : rien (pas de « 0,00 € » inutile)', (
      tester,
    ) async {
      await pump(tester, const []);
      expect(find.byKey(const Key('carte_dashboard_retard')), findsNothing);
    });

    testWidgets(
      'montants « En retard » et « À recevoir ce mois-ci », clic → Recettes',
      (tester) async {
        var ouvert = 0;
        await pump(tester, [
          _rec(1, DateTime(2026, 11, 1)), // retard 450
          _rec(2, DateTime(2026, 11, 20)), // ce mois 450
          _rec(3, DateTime(2026, 11, 22), montant: 300),
        ], onVoir: () => ouvert++);
        expect(find.text('En retard'), findsOneWidget);
        expect(find.text('À recevoir ce mois-ci'), findsOneWidget);
        expect(find.textContaining('450,00'), findsNWidgets(1));
        expect(find.textContaining('750,00'), findsOneWidget);
        await tester.tap(find.byKey(const Key('carte_dashboard_retard')));
        await tester.tap(find.byKey(const Key('carte_dashboard_mois')));
        expect(ouvert, 2);
      },
    );

    testWidgets('aucun retard : le dit, sans alarme', (tester) async {
      await pump(tester, [_rec(1, DateTime(2026, 11, 20))]);
      expect(find.text('Aucun retard'), findsOneWidget);
    });

    testWidgets('360 px : pas de débordement', (tester) async {
      await pump(tester, [_rec(1, DateTime(2026, 11, 1))], w: 360);
      expect(tester.takeException(), isNull);
    });
  });

  group('PartialLoadBanner', () {
    testWidgets('dit ce qui manque et propose Réessayer', (tester) async {
      var n = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PartialLoadBanner(onRetry: () => n++)),
        ),
      );
      expect(
        find.textContaining(
          "Certaines informations n'ont pas pu être chargées",
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Réessayer'));
      expect(n, 1);
    });
  });

  group('CreerLocataireDialog (réutilisé hors EDL)', () {
    testWidgets('nom + e-mail obligatoires : message, aucun appel réseau', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showDialog<void>(
                  context: c,
                  builder: (_) =>
                      const CreerLocataireDialog(proprietaireId: 'p'),
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
      expect(find.text('Inviter un locataire'), findsOneWidget);
      await tester.tap(find.text('Créer et inviter'));
      await tester.pump();
      expect(
        find.text("Le nom et l'e-mail sont obligatoires."),
        findsOneWidget,
      );
    });

    testWidgets(
        'e-mail déjà pris : message complet (non tronqué) et effacé dès que '
        "l'e-mail change", (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showDialog<void>(
                  context: c,
                  builder: (_) => CreerLocataireDialog(
                    proprietaireId: 'p',
                    emailExistsCheck: (_) async => true,
                  ),
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nom complet *'),
        'Jean Dupont',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'E-mail *'),
        'jean@example.com',
      );
      await tester.tap(find.text('Créer et inviter'));
      await tester.pumpAndSettle();
      const erreur = 'Cet e-mail est déjà enregistré. Recherchez ce locataire '
          'par son e-mail complet dans le champ de recherche.';
      final texte = find.text(erreur);
      expect(texte, findsOneWidget);
      // Non tronqué : le champ autorise plusieurs lignes et le message
      // occupe bien plus d'une ligne (≈ 16 px) à cette largeur.
      expect(tester.widget<Text>(texte).maxLines, greaterThan(1));
      expect(tester.getSize(texte).height, greaterThan(30));

      // Modifier l'e-mail efface l'erreur (elle parlait de l'ancienne valeur).
      await tester.enterText(
        find.widgetWithText(TextField, 'E-mail *'),
        'autre@example.com',
      );
      await tester.pump();
      expect(find.text(erreur), findsNothing);
    });
  });
}
