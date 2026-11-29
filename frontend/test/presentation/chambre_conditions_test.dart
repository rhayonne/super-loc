import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/presentation/chambres/chambre_card.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/utils/currency.dart';
import 'package:material_ui/material_ui.dart';

ChambreModel _chambre({
  double? prix,
  double? depot,
  int? bail,
  bool? meuble,
  bool estLoue = false,
}) =>
    ChambreModel(
      id: 1,
      immeubleId: 10,
      roomName: 'Chambre Soleil',
      m2: 12,
      prixLoyer: prix,
      depotGarantieMois: depot,
      dureeBailMois: bail,
      immeubleLocationMeuble: meuble,
      immeubleName: 'Résidence Test',
      estLoue: estLoue,
    );

Future<void> _pump(WidgetTester tester, Widget child, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('helpers purs', () {
    test('loyerLabel : rond sans décimales, null/0 → null', () {
      expect(loyerLabel(420), '${formatEurosCompact(420)} / mois');
      expect(loyerLabel(420), contains('420'));
      expect(loyerLabel(420.5), contains('420,50'));
      expect(loyerLabel(null), isNull);
      expect(loyerLabel(0), isNull);
      expect(loyerAPartirDeLabel(null), isNull);
      expect(loyerAPartirDeLabel(300), startsWith('à partir de '));
    });

    test('dépôt : mois sans « .0 », montant = mois × loyer', () {
      expect(depotMoisLabel(1), '1 mois');
      expect(depotMoisLabel(1.5), '1,5 mois');
      expect(depotMoisLabel(null), isNull);
      expect(depotMoisLabel(0), isNull);
      expect(depotMontant(2, 400), 800);
      expect(depotMontant(2, null), isNull);
      expect(depotDetailLabel(1, 420), contains('1 mois'));
      expect(depotDetailLabel(1, 420), contains('420'));
      expect(depotDetailLabel(1, null), '1 mois');
    });

    test('puces : seulement les données connues', () {
      expect(chambreConditionChips(_chambre()), isEmpty);
      expect(
        chambreConditionChips(
            _chambre(depot: 1, bail: 12, meuble: true)),
        ['Meublée', 'Dépôt 1 mois', 'Bail 12 mois'],
      );
      expect(chambreConditionChips(_chambre(meuble: false)), ['Non meublée']);
    });

    test('loyerMinimum ignore null et zéro', () {
      expect(
        loyerMinimum([_chambre(prix: 500), _chambre(), _chambre(prix: 0),
          _chambre(prix: 350)]),
        350,
      );
      expect(loyerMinimum([_chambre()]), isNull);
    });

    test('disponibilité : RPC prime, sinon est_loue', () {
      final c = _chambre();
      expect(disponibiliteLabel(null, c), 'Disponible immédiatement');
      expect(disponibiliteLabel(null, _chambre(estLoue: true)),
          'Actuellement louée');
      expect(
        disponibiliteLabel(
          ChambreDisponibiliteModel(
            chambreId: 1,
            disponible: false,
            dateDisponible: DateTime(2027, 3, 5),
          ),
          c,
        ),
        // La RPC renvoie la FIN du bail (05/03) : libre le lendemain.
        'Libre à partir du 06/03/2027',
      );
    });

    test('dateLibre : fin de bail + 1 jour, y compris en fin de mois', () {
      final louee = ChambreDisponibiliteModel(
        chambreId: 1,
        disponible: false,
        dateDisponible: DateTime(2027, 11, 30),
      );
      expect(louee.dateLibre, DateTime(2027, 12, 1));
      expect(loueeLabel(louee), 'Libre à partir du 01/12/2027');
      // Le filtre « Disponible à partir du » suit la même date.
      expect(louee.disponibleAvant(DateTime(2027, 11, 30)), isFalse);
      expect(louee.disponibleAvant(DateTime(2027, 12, 1)), isTrue);

      // Chambre déjà libre : la date n'est pas décalée.
      final libre = ChambreDisponibiliteModel(
        chambreId: 1,
        disponible: true,
        dateDisponible: DateTime(2026, 11, 16),
      );
      expect(libre.dateLibre, DateTime(2026, 11, 16));

      // Louée sans fin de bail connue.
      const inconnue =
          ChambreDisponibiliteModel(chambreId: 1, disponible: false);
      expect(inconnue.dateLibre, isNull);
      expect(loueeLabel(inconnue), 'Actuellement louée');
      expect(loueeLabel(null), 'Actuellement louée');
    });

    test('titre de section : compte tout, précise les disponibles', () {
      expect(chambresSectionTitle(2, 0), 'Chambres (2) — aucune disponible');
      expect(chambresSectionTitle(2, 1), 'Chambres (2) — 1 disponible');
      expect(chambresSectionTitle(3, 2), 'Chambres (3) — 2 disponibles');
      expect(chambresSectionTitle(0, 0), 'Chambres (0)');
    });
  });

  group('ChambreCard', () {
    for (final size in const [Size(170, 274), Size(380, 470)]) {
      testWidgets('loyer + puces affichés, sans débordement (${size.width})',
          (tester) async {
        await _pump(
          tester,
          SizedBox(
            width: size.width,
            height: size.height,
            child: ChambreCard(
              chambre: _chambre(prix: 420, depot: 1, bail: 12, meuble: true),
              onTap: () {},
              disponibilite: ChambreDisponibiliteModel(
                chambreId: 1,
                disponible: false,
                dateDisponible: DateTime(2027, 3, 5),
              ),
            ),
          ),
          Size(size.width + 40, size.height + 40),
        );
        expect(find.text(loyerLabel(420)!), findsOneWidget);
        expect(find.text('Libre à partir du 06/03/2027'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (size.width > 300) {
          expect(find.text('Meublée'), findsOneWidget);
          expect(find.text('Dépôt 1 mois'), findsOneWidget);
          expect(find.text('Bail 12 mois'), findsOneWidget);
        }
      });
    }

    testWidgets('valeurs nulles : rien d\'absurde', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 380,
          height: 470,
          child: ChambreCard(chambre: _chambre(), onTap: () {}),
        ),
        const Size(420, 500),
      );
      expect(find.textContaining('null'), findsNothing);
      expect(find.textContaining('€'), findsNothing);
      expect(find.textContaining('mois'), findsNothing);
      expect(find.text('Meublée'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pas de trou : la photo absorbe le surplus de hauteur',
        (tester) async {
      // Cellule 380×480 sans charges (fiche immeuble) : avant, la photo
      // restait en 16:9 et ~50 px vides séparaient l'adresse des puces.
      await _pump(
        tester,
        SizedBox(
          width: 380,
          height: 480,
          child: ChambreCard(
            chambre: _chambre(prix: 420, depot: 1, bail: 12, meuble: true),
            onTap: () {},
          ),
        ),
        const Size(420, 520),
      );
      expect(tester.takeException(), isNull);
      final adresse = tester.getRect(find.text('Résidence Test'));
      final puce = tester.getRect(find.text('Meublée'));
      // Le bloc de puces (dernier `Wrap` de la carte, 1 ou 2 rangées).
      final puces = tester.getRect(
        find
            .descendant(
              of: find.byType(ChambreCard),
              matching: find.byType(Wrap),
            )
            .last,
      );
      final bouton = tester.getRect(find.text('Voir détails'));
      // Les puces suivent l'adresse de près, et le bouton suit les puces
      // (marges + moitié de la hauteur du bouton, pas un trou).
      expect(puce.top - adresse.bottom, lessThan(24));
      expect(bouton.top - puces.bottom, lessThan(32));
    });

    testWidgets('chambre libre : badge « Disponible »', (tester) async {
      await _pump(
        tester,
        SizedBox(
          width: 380,
          height: 470,
          child: ChambreCard(
            chambre: _chambre(prix: 300),
            onTap: () {},
            disponibilite: const ChambreDisponibiliteModel(
                chambreId: 1, disponible: true),
          ),
        ),
        const Size(420, 500),
      );
      expect(find.text('Disponible'), findsOneWidget);
    });
  });

  group('ChambreConditionsBlock', () {
    testWidgets('toutes les conditions connues', (tester) async {
      await _pump(
        tester,
        ChambreConditionsBlock(
          chambre: _chambre(prix: 400, depot: 2, bail: 12, meuble: true),
          disponibilite: ChambreDisponibiliteModel(
            chambreId: 1,
            disponible: false,
            dateDisponible: DateTime(2027, 1, 31),
          ),
        ),
        const Size(500, 600),
      );
      expect(find.text('Conditions'), findsOneWidget);
      expect(find.text(loyerLabel(400)!), findsOneWidget);
      // 2 mois × 400 € = 800 €
      expect(find.text(depotDetailLabel(2, 400)!), findsOneWidget);
      expect(find.textContaining('800'), findsOneWidget);
      expect(find.text('12 mois'), findsOneWidget);
      expect(find.text('Meublé'), findsOneWidget);
      expect(find.text('Libre à partir du 01/02/2027'), findsOneWidget);
    });

    testWidgets('tout inconnu : « Non renseigné », jamais « null »',
        (tester) async {
      await _pump(
        tester,
        ChambreConditionsBlock(chambre: _chambre()),
        const Size(500, 600),
      );
      expect(find.text('Non renseigné'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(find.text('Dépôt de garantie'), findsNothing);
      expect(find.text('Durée du bail'), findsNothing);
      expect(find.text('Disponible immédiatement'), findsOneWidget);
    });
  });
}
