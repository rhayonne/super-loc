import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/presentation/widgets/parcours_sections.dart';
import 'package:habitafrance/presentation/widgets/prochaines_etapes_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

EtatDesLieuxModel _edl({
  bool signe = true,
  bool bailLocataire = true,
  String typeBail = 'location',
}) => EtatDesLieuxModel(
  id: 1,
  proprietaireId: 'p',
  locataireId: 'loc-1',
  immeubleId: 1,
  chambreId: 10,
  typeBail: typeBail,
  typeEdl: 'entree',
  dateEtatLieux: DateTime(2026, 12, 1),
  situation: SituationEdl.finalise,
  locataireAccepte: true,
  createdAt: DateTime(2026, 11, 1),
  partie: PartieEdl.commune,
  dateDebutBail: DateTime(2026, 12, 1),
  immeubleNom: 'Les Tilleuls',
  locataireNom: 'Camille Martin',
  proprietaireSignatureUrl: 'doc:p',
  locataireSignatureUrl: 'doc:l',
  bailProprietaireSignatureUrl: signe ? 'doc:bp' : null,
  bailLocataireSignatureUrl: bailLocataire ? 'doc:bl' : null,
);

RecetteModel _rec({
  int id = 1,
  String? notes,
  String statut = 'a_recevoir',
  double montant = 450,
}) => RecetteModel(
  id: id,
  ownerId: 'p',
  locataireId: 'loc-1',
  edlId: 1,
  chambreId: 10,
  montant: montant,
  dateEcheance: DateTime(2026, 12, 1),
  statut: statut,
  notes: notes,
  createdAt: DateTime(2026, 11, 1),
);

final _now = DateTime(2026, 11, 24);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: 700, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ProchainesEtapesCard', () {
    testWidgets('locataire : items, J-…, mention non juridique',
        (tester) async {
      await _pump(
        tester,
        ProchainesEtapesCard(
          edl: _edl(),
          recettes: [
            _rec(notes: 'Dépôt de garantie'),
            _rec(id: 2),
          ],
          now: _now,
        ),
      );
      expect(find.text('Prochaines étapes'), findsOneWidget);
      expect(find.text('Verser le dépôt de garantie'), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-j-depot')), findsOneWidget);
      expect(find.text('J-7'), findsWidgets);
      expect(find.textContaining('ne constitue pas un conseil juridique'),
          findsOneWidget);
      expect(find.textContaining('caf.fr'), findsWidgets);
    });

    testWidgets('cocher un item non déductible le persiste et met à jour',
        (tester) async {
      await _pump(
        tester,
        ProchainesEtapesCard(edl: _edl(), recettes: const [], now: _now),
      );
      await tester.tap(find.byKey(const ValueKey('guide-check-assurance')));
      await tester.pumpAndSettle();
      final cb = tester.widget<Checkbox>(
        find.byKey(const ValueKey('guide-check-assurance')),
      );
      expect(cb.value, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('guide_done_locataire_1'), ['assurance']);

      // Un item déduit n'a pas de case à cocher.
      expect(find.byKey(const ValueKey('guide-check-cles')), findsNothing);
    });

    testWidgets('une coche enregistrée est restaurée au montage',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'guide_done_locataire_1': ['assurance'],
      });
      await _pump(
        tester,
        ProchainesEtapesCard(edl: _edl(), recettes: const [], now: _now),
      );
      final cb = tester.widget<Checkbox>(
        find.byKey(const ValueKey('guide-check-assurance')),
      );
      expect(cb.value, isTrue);
    });

    testWidgets('le lien caf.fr s’ouvre via le callback', (tester) async {
      Uri? ouvert;
      await _pump(
        tester,
        ProchainesEtapesCard(
          edl: _edl(),
          recettes: const [],
          now: _now,
          onOpenUrl: (u) async => ouvert = u,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('guide-link-aideLogement')));
      expect(ouvert.toString(), 'https://www.caf.fr');
    });

    testWidgets('disparaît quand tout est fait', (tester) async {
      SharedPreferences.setMockInitialValues({
        'guide_done_locataire_1': ['assurance', 'contrats', 'aideLogement', 'adresse'],
      });
      await _pump(
        tester,
        ProchainesEtapesCard(
          edl: _edl(),
          recettes: [
            _rec(notes: 'Dépôt de garantie', statut: 'recu'),
            _rec(id: 2, statut: 'recu'),
          ],
          now: DateTime(2026, 12, 3),
        ),
      );
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);
    });

    testWidgets('disparaît une fois périmé', (tester) async {
      await _pump(
        tester,
        ProchainesEtapesCard(
          edl: _edl(),
          recettes: const [],
          now: DateTime(2027, 3, 1),
        ),
      );
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);
    });

    testWidgets('propriétaire : version « Suivi », 4 items', (tester) async {
      await _pump(
        tester,
        ProchainesEtapesCard(
          edl: _edl(),
          recettes: [_rec(notes: 'Dépôt de garantie'), _rec(id: 2)],
          viewerRole: kRoleProprietaire,
          contexte: 'Camille Martin · Les Tilleuls',
          now: _now,
        ),
      );
      expect(find.text('Suivi après signature'), findsOneWidget);
      expect(find.text('Camille Martin · Les Tilleuls'), findsOneWidget);
      expect(find.text('Dépôt de garantie à recevoir'), findsOneWidget);
      expect(find.textContaining('caf.fr'), findsNothing);
    });

    testWidgets('mobile (320 px) : pas de débordement', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                child: ProchainesEtapesCard(
                  edl: _edl(),
                  recettes: [_rec(notes: 'Dépôt de garantie'), _rec(id: 2)],
                  now: _now,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('LocataireParcoursSection', () {
    testWidgets('contrat à signer : frise + prochaine étape + action',
        (tester) async {
      final actions = <ParcoursAction>[];
      await _pump(
        tester,
        LocataireParcoursSection(
          now: _now,
          onAction: actions.add,
          loader: () async => LocataireParcoursData(
            edls: [_edl(signe: true, bailLocataire: false)],
          ),
        ),
      );
      expect(find.text('Mon parcours'), findsOneWidget);
      expect(find.text('Prochaine étape : signer le bail.'), findsOneWidget);
      await tester.tap(find.text('Signer le bail'));
      expect(actions, [ParcoursAction.openEdl]);
      // Bail pas encore signé des deux : pas de guide.
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);
    });

    testWidgets('bail signé : frise complète + guide sous la frise',
        (tester) async {
      await _pump(
        tester,
        LocataireParcoursSection(
          now: _now,
          onAction: (_) {},
          loader: () async => LocataireParcoursData(
            edls: [_edl()],
            // Échéances générées → frise toute « faite » (reste visible).
            recettes: [_rec(notes: 'Dépôt de garantie'), _rec(id: 2)],
          ),
        ),
      );
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsOneWidget);
      expect(find.text('Mon parcours'), findsOneWidget);
      expect(find.text('Parcours du contrat complet — tout est en ordre'), findsOneWidget);
    });

    testWidgets('rien à suivre → ne rend rien', (tester) async {
      await _pump(
        tester,
        LocataireParcoursSection(
          onAction: (_) {},
          loader: () async => const LocataireParcoursData(),
        ),
      );
      expect(find.text('Mon parcours'), findsNothing);
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);
    });
  });

  group('ParcoursLocatairesSection (propriétaire)', () {
    testWidgets('une ligne par contrat, nom du locataire, action vers l’EDL',
        (tester) async {
      final actions = <ParcoursAction>[];
      await _pump(
        tester,
        ParcoursLocatairesSection(
          now: _now,
          edls: [_edl(signe: false, bailLocataire: false)],
          onAction: actions.add,
          loader: () async => const ProprietaireParcoursData(),
        ),
      );
      expect(find.text('Parcours des locataires'), findsOneWidget);
      expect(find.text('Camille Martin'), findsOneWidget);
      expect(find.text('Prochaine étape : signer le bail.'), findsOneWidget);
      await tester.tap(find.text('Signer le bail'));
      expect(actions, [ParcoursAction.openEdl]);
    });

    testWidgets('EDL d’un collègue d’entreprise : ignoré, jamais « bloqué »',
        (tester) async {
      // Bail signé des deux, SANS recette lisible : pour mon propre contrat ce
      // serait « bloqué » ; pour un collègue (recettes hors RLS) rien ne doit
      // s'afficher.
      await _pump(
        tester,
        ParcoursLocatairesSection(
          now: _now,
          ownerId: 'moi',
          edls: [_edl()], // proprietaireId = 'p' (un collègue)
          onAction: (_) {},
          loader: () async => const ProprietaireParcoursData(),
        ),
      );
      expect(find.text('Parcours des locataires'), findsNothing);
      expect(find.textContaining('générer les échéances'), findsNothing);
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);

      // Le même contrat, quand c'est le MIEN, est bien signalé bloqué.
      await _pump(
        tester,
        ParcoursLocatairesSection(
          now: _now,
          ownerId: 'p',
          edls: [_edl()],
          onAction: (_) {},
          loader: () async => const ProprietaireParcoursData(),
        ),
      );
      expect(find.text('Parcours des locataires'), findsOneWidget);
      expect(find.textContaining('générer les échéances'), findsOneWidget);
    });

    testWidgets('lecture des recettes en échec : pas de faux « bloqué »',
        (tester) async {
      await _pump(
        tester,
        ParcoursLocatairesSection(
          now: _now,
          ownerId: 'p',
          edls: [_edl()],
          onAction: (_) {},
          loader: () async =>
              const ProprietaireParcoursData(recettesConnues: false),
        ),
      );
      expect(find.text('Parcours des locataires'), findsNothing);
      expect(find.textContaining('générer les échéances'), findsNothing);
      expect(find.byKey(const ValueKey('prochaines-etapes')), findsNothing);
    });

    testWidgets('plafonne les lignes et résume le reste', (tester) async {
      EtatDesLieuxModel e(int id) => EtatDesLieuxModel(
        id: id,
        proprietaireId: 'p',
        locataireId: 'l$id',
        immeubleId: 1,
        chambreId: id,
        typeBail: 'location',
        typeEdl: 'entree',
        dateEtatLieux: DateTime(2026, 11, 1),
        situation: SituationEdl.enCours,
        createdAt: DateTime(2026, 11, 1),
        partie: PartieEdl.commune,
        locataireNom: 'Locataire $id',
      );
      await _pump(
        tester,
        ParcoursLocatairesSection(
          maxRows: 2,
          edls: [e(1), e(2), e(3), e(4)],
          onAction: (_) {},
          loader: () async => const ProprietaireParcoursData(),
        ),
      );
      expect(find.text('Locataire 1'), findsOneWidget);
      expect(find.text('Locataire 3'), findsNothing);
      expect(find.text('+ 2 autres contrats en cours'), findsOneWidget);
    });

    testWidgets('aucun EDL → section absente', (tester) async {
      await _pump(
        tester,
        ParcoursLocatairesSection(
          edls: const [],
          onAction: (_) {},
          loader: () async => const ProprietaireParcoursData(),
        ),
      );
      expect(find.text('Parcours des locataires'), findsNothing);
    });
  });
}
