import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/parcours_stepper.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

ParcoursResume _resume({
  bool bloque = false,
  bool bailSigne = false,
  bool echeances = false,
}) {
  final edl = EtatDesLieuxModel(
    id: 1,
    proprietaireId: 'p',
    immeubleId: 1,
    typeBail: 'location',
    typeEdl: 'entree',
    dateEtatLieux: DateTime(2026, 11, 1),
    situation: SituationEdl.finalise,
    locataireAccepte: true,
    createdAt: DateTime(2026, 11, 1),
    partie: PartieEdl.commune,
    bailProprietaireSignatureUrl: (bailSigne || bloque) ? 'doc:p' : null,
    bailLocataireSignatureUrl: (bailSigne || bloque) ? 'doc:l' : null,
  );
  return computeParcours(
    viewerRole: kRoleProprietaire,
    edl: edl,
    echeancesGenerees: echeances,
    now: DateTime(2026, 11, 17),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required double width,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
}

BoxDecoration _dotDecoration(WidgetTester tester, ParcoursEtape e) {
  final dot = find.descendant(
    of: find.byKey(ValueKey('parcours-etape-${e.name}')),
    matching: find.byType(Container),
  );
  final c = tester.widgetList<Container>(dot).firstWhere(
    (c) => c.decoration is BoxDecoration &&
        (c.decoration as BoxDecoration).shape == BoxShape.circle,
  );
  return c.decoration as BoxDecoration;
}

void main() {
  group('ParcoursStepper — disposition', () {
    testWidgets('≥ 700 px → horizontal', (tester) async {
      await _pump(tester, ParcoursStepper.resume(_resume()), width: 701);
      expect(find.byKey(const ValueKey('parcours-horizontal')), findsOneWidget);
      expect(find.byKey(const ValueKey('parcours-vertical')), findsNothing);
      // Les 5 étapes, libellés visibles.
      for (final e in ParcoursEtape.values) {
        expect(find.text(e.label), findsOneWidget);
      }
    });

    testWidgets('< 700 px → vertical', (tester) async {
      await _pump(tester, ParcoursStepper.resume(_resume()), width: 699);
      expect(find.byKey(const ValueKey('parcours-vertical')), findsOneWidget);
      expect(find.byKey(const ValueKey('parcours-horizontal')), findsNothing);
      for (final e in ParcoursEtape.values) {
        expect(find.text(e.label), findsOneWidget);
      }
    });

    testWidgets('sur 320 px la frise verticale ne déborde pas', (tester) async {
      await _pump(tester, ParcoursStepper.resume(_resume()), width: 320);
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact : pastilles, libellés seulement si la place le permet',
        (tester) async {
      await _pump(
        tester,
        ParcoursStepper.resume(_resume(), compact: true),
        width: 600,
      );
      expect(find.byKey(const ValueKey('parcours-compact')), findsOneWidget);
      expect(find.text('Contact'), findsOneWidget);

      await _pump(
        tester,
        ParcoursStepper.resume(_resume(), compact: true),
        width: 320,
      );
      expect(find.text('Contact'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('ParcoursStepper — frise compacte (alignement, lisibilité)', () {
    testWidgets(
      'toutes les pastilles sur la même ligne, cliquables ou non',
      (tester) async {
        // Les deux premières étapes cliquables (cible 44 px), les autres non :
        // c'était la source du décalage vertical.
        await _pump(
          tester,
          ParcoursStepper.resume(
            _resume(),
            compact: true,
            onTap: {
              ParcoursEtape.contact: () {},
              ParcoursEtape.visite: () {},
            },
          ),
          width: 900,
        );
        final dy = [
          for (final e in ParcoursEtape.values)
            tester
                .getCenter(find.byKey(ValueKey('parcours-etape-${e.name}')))
                .dy,
        ];
        for (final d in dy) {
          expect(d, closeTo(dy.first, 0.01));
        }
      },
    );

    testWidgets('libellés ≥ 11 px et contraste AA (token du thème)', (
      tester,
    ) async {
      await _pump(
        tester,
        ParcoursStepper.resume(_resume(), compact: true),
        width: 900,
      );
      for (final e in ParcoursEtape.values) {
        final t = tester.widget<Text>(find.text(e.label));
        expect(t.style!.fontSize, greaterThanOrEqualTo(11));
      }
      final echeances = tester.widget<Text>(
        find.text(ParcoursEtape.echeances.label),
      );
      expect(echeances.style!.color, AppColors.onSurfaceVariant);
    });

    testWidgets('largeur plafonnée à 720 px et alignée à gauche', (
      tester,
    ) async {
      await _pump(
        tester,
        ParcoursStepper.resume(_resume(), compact: true),
        width: 1400,
      );
      final r = tester.getRect(
        find
            .descendant(
              of: find.byKey(const ValueKey('parcours-compact')),
              matching: find.byType(Row),
            )
            .first,
      );
      expect(r.width, lessThanOrEqualTo(ParcoursStepper.maxWidth));
      expect(r.left, 0);
    });
  });

  group('ParcoursStepper — états', () {
    testWidgets('fait = success ; en cours = primary (anneau) ; à faire neutre',
        (tester) async {
      await _pump(tester, ParcoursStepper.resume(_resume()), width: 900);
      // Contact et EDL faits ; bail en cours (courant) ; échéances à faire.
      expect(_dotDecoration(tester, ParcoursEtape.contact).color,
          AppColors.success);
      final bail = _dotDecoration(tester, ParcoursEtape.bail);
      expect(bail.color, AppColors.primary);
      expect((bail.border as Border).top.width, 3); // étape courante
      final ech = _dotDecoration(tester, ParcoursEtape.echeances);
      expect(ech.color, AppColors.surfaceContainerHigh);
      // La visite facultative est neutre et jamais mise en avant.
      final visite = _dotDecoration(tester, ParcoursEtape.visite);
      expect(visite.color, AppColors.surfaceContainerHigh);
      expect((visite.border as Border).top.width, 1);
      expect(find.text('Facultatif'), findsOneWidget);
    });

    testWidgets('bloqué = error', (tester) async {
      await _pump(
        tester,
        ParcoursStepper.resume(_resume(bloque: true)),
        width: 900,
      );
      expect(_dotDecoration(tester, ParcoursEtape.echeances).color,
          AppColors.error);
      expect(find.text('Bloqué'), findsOneWidget);
    });

    testWidgets('parcours terminé : toutes les étapes faites, aucune courante',
        (tester) async {
      await _pump(
        tester,
        ParcoursStepper.resume(_resume(bailSigne: true, echeances: true)),
        width: 900,
      );
      expect(_dotDecoration(tester, ParcoursEtape.echeances).color,
          AppColors.success);
      expect(find.text('En cours'), findsNothing);
    });

    testWidgets('accessibilité : libellé « étape : état » par pastille',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, ParcoursStepper.resume(_resume()), width: 900);
      expect(
        find.bySemanticsLabel('Bail signé : en cours (étape en cours)'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('ParcoursStepper — étapes cliquables', () {
    testWidgets('seules les étapes avec destination réagissent',
        (tester) async {
      final taps = <ParcoursEtape>[];
      await _pump(
        tester,
        ParcoursStepper.resume(
          _resume(),
          onTap: {
            ParcoursEtape.edlEntree: () => taps.add(ParcoursEtape.edlEntree),
            ParcoursEtape.bail: () => taps.add(ParcoursEtape.bail),
          },
        ),
        width: 900,
      );
      await tester.tap(find.byKey(const ValueKey('parcours-etape-bail')));
      await tester.tap(find.byKey(const ValueKey('parcours-etape-edlEntree')));
      await tester.tap(find.byKey(const ValueKey('parcours-etape-contact')));
      expect(taps, [ParcoursEtape.bail, ParcoursEtape.edlEntree]);
    });

    testWidgets('cible tactile ≥ 44 px même en compact', (tester) async {
      await _pump(
        tester,
        ParcoursStepper.resume(
          _resume(),
          compact: true,
          onTap: {ParcoursEtape.bail: () {}},
        ),
        width: 600,
      );
      final size = tester.getSize(
        find.byKey(const ValueKey('parcours-etape-bail')),
      );
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, greaterThanOrEqualTo(44));
    });
  });

  group('ParcoursRowCard', () {
    testWidgets('affiche titre, lieu, prochaine étape et bouton d’action',
        (tester) async {
      var clics = 0;
      final r = _resume();
      await _pump(
        tester,
        ParcoursRowCard(
          titre: 'Camille Martin',
          lieu: 'Les Tilleuls — Chambre 3',
          resume: r,
          onAction: () => clics++,
        ),
        width: 800,
      );
      expect(find.text('Camille Martin'), findsOneWidget);
      expect(find.text('Les Tilleuls — Chambre 3'), findsOneWidget);
      expect(find.text(r.prochaine), findsOneWidget);
      await tester.tap(find.text(r.actionLabel!));
      expect(clics, 1);
    });

    testWidgets('contrat complet : frise « faite » + message, sans bouton',
        (tester) async {
      final r = _resume(bailSigne: true, echeances: true);
      expect(r.complet, isTrue);
      await _pump(
        tester,
        ParcoursRowCard(
          titre: 'Camille Martin',
          lieu: 'Les Tilleuls — Chambre 3',
          resume: r,
          compact: true,
          onAction: () {},
        ),
        width: 800,
      );
      expect(find.text('Parcours du contrat complet — tout est en ordre'), findsOneWidget);
      expect(find.byType(AppButton), findsNothing);
      expect(_dotDecoration(tester, ParcoursEtape.echeances).color,
          AppColors.success);
    });

    testWidgets('sans action : pas de bouton (locataire en attente)',
        (tester) async {
      final r = computeParcours(
        viewerRole: kRoleLocataire,
        edl: EtatDesLieuxModel(
          id: 1,
          proprietaireId: 'p',
          immeubleId: 1,
          typeBail: 'location',
          typeEdl: 'entree',
          dateEtatLieux: DateTime(2026, 11, 1),
          situation: SituationEdl.finalise,
          locataireAccepte: true,
          createdAt: DateTime(2026, 11, 1),
          partie: PartieEdl.commune,
          bailProprietaireSignatureUrl: 'doc:p',
          bailLocataireSignatureUrl: 'doc:l',
        ),
        now: DateTime(2026, 11, 17),
      );
      await _pump(
        tester,
        ParcoursRowCard(lieu: 'Lieu', resume: r),
        width: 400,
      );
      expect(find.byType(AppButton), findsNothing);
      expect(find.text(r.prochaine), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
