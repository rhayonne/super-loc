import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/edl_finalisation_recap.dart';
import 'package:habitafrance/utils/currency.dart';
import 'package:habitafrance/utils/signature_pad.dart';

Map<String, String> _asMap(EdlFinalisationResume r) => {
  for (final l in r.lines) l.label: l.value,
};

String _allText(EdlFinalisationResume r) =>
    [...r.lines.map((l) => '${l.label} ${l.value}'), ...r.consequences]
        .join('\n');

void main() {
  group('buildEdlFinalisationResume', () {
    test('individuel avec garant : toutes les lignes + conséquences', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: ['Alice Martin'],
        immeuble: 'Colocation test',
        chambre: 'Chambre 1',
        loyer: 450,
        depotMois: 2,
        dateDebut: DateTime(2026, 12, 1),
        dateFin: DateTime(2027, 11, 30),
        dureeMois: 12,
        cautionMode: 'Virement (SEPA)',
        avenantWindowDays: 30,
        avecGarant: true,
      );
      final m = _asMap(r);
      expect(m['Locataire'], 'Alice Martin');
      expect(m['Immeuble'], 'Colocation test');
      expect(m['Chambre'], 'Chambre 1');
      expect(m['Loyer mensuel'], formatEuros(450));
      expect(
        m['Dépôt de garantie'],
        '2 mois × ${formatEuros(450)} = ${formatEuros(900)}',
      );
      expect(m['Début du bail'], '01/12/2026');
      expect(m['Fin du bail'], '30/11/2027 (12 mois)');
      expect(m['Règlement de la caution'], 'Virement (SEPA)');
      expect(m["Fenêtre d'avenant"], '30 jours');
      expect(m['Garant'], 'Avec garant');
      expect(r.consequences, hasLength(2));
      expect(
        r.consequences[0],
        "L'état des lieux sera verrouillé (plus de modification).",
      );
      expect(
        r.consequences[1],
        "Alice Martin sera notifié(e) par e-mail et devra l'accepter et le "
        'signer.',
      );
      expect(_allText(r), isNot(contains('null')));
    });

    test('location : pas de ligne Chambre, plusieurs locataires', () {
      final r = buildEdlFinalisationResume(
        individuel: false,
        entree: true,
        locataires: ['Alice', 'Bob', 'Chloé'],
        immeuble: 'Maison',
        loyer: 1200,
        depotMois: 1,
        dateDebut: DateTime(2026, 9, 1),
        dateFin: DateTime(2027, 8, 31),
        cautionMode: 'Chèque',
        avenantWindowDays: 0,
        avecGarant: false,
      );
      final m = _asMap(r);
      expect(m.containsKey('Chambre'), isFalse);
      expect(m['Locataires'], 'Alice, Bob et Chloé');
      expect(
        m['Dépôt de garantie'],
        '1 mois × ${formatEuros(1200)} = ${formatEuros(1200)}',
      );
      expect(m["Fenêtre d'avenant"], 'Sans avenant');
      expect(m['Garant'], 'Sans garant');
      expect(m['Fin du bail'], '31/08/2027');
      expect(
        r.consequences[1],
        "Alice, Bob et Chloé seront notifié(e)s par e-mail et devront "
        "l'accepter et le signer.",
      );
    });

    test('dépôt fractionnaire : « 1,5 mois », jamais « 1.5 »', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: ['A'],
        immeuble: 'I',
        chambre: 'C',
        loyer: 400,
        depotMois: 1.5,
      );
      expect(
        _asMap(r)['Dépôt de garantie'],
        '1,5 mois × ${formatEuros(400)} = ${formatEuros(600)}',
      );
    });

    test('valeurs nulles : « Non renseigné », jamais « null »', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: const [],
        immeuble: '',
        chambre: null,
      );
      final m = _asMap(r);
      for (final k in [
        'Locataire',
        'Immeuble',
        'Chambre',
        'Loyer mensuel',
        'Dépôt de garantie',
        'Début du bail',
        'Fin du bail',
        'Règlement de la caution',
        "Fenêtre d'avenant",
        'Garant',
      ]) {
        expect(m[k], kResumeNonRenseigne, reason: k);
      }
      expect(_allText(r), isNot(contains('null')));
      expect(r.consequences.last, contains('personne ne sera prévenu'));
    });

    test('dépôt connu mais loyer inconnu : seulement les mois', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: ['A'],
        immeuble: 'I',
        chambre: 'C',
        depotMois: 2,
      );
      expect(_asMap(r)['Dépôt de garantie'], '2 mois');
    });

    test('sortie : ni loyer, ni caution, ni garant', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: false,
        locataires: ['Alice'],
        immeuble: 'I',
        chambre: 'C',
      );
      expect(
        _asMap(r).keys,
        containsAll(['Locataire', 'Immeuble', 'Chambre']),
      );
      expect(_asMap(r).containsKey('Loyer mensuel'), isFalse);
      expect(_asMap(r).containsKey('Garant'), isFalse);
      expect(_allText(r), isNot(contains('null')));
    });

    test('notifiés : seuls les locataires avec compte sont promis', () {
      final r = buildEdlFinalisationResume(
        individuel: false,
        entree: true,
        locataires: ['Alice', 'Invité sans compte'],
        notifies: ['Alice'],
        immeuble: 'I',
      );
      expect(r.consequences[1], startsWith('Alice sera notifié(e)'));
      expect(r.consequences[1], isNot(contains('Invité')));
    });
  });

  group('edlFinalisationConfirmation', () {
    test('un, plusieurs, aucun', () {
      expect(
        edlFinalisationConfirmation(['Alice']),
        'État des lieux finalisé. Alice a été notifié(e).',
      );
      expect(
        edlFinalisationConfirmation(['Alice', 'Bob']),
        'État des lieux finalisé. Alice et Bob ont été notifié(e)s.',
      );
      expect(edlFinalisationConfirmation(const []), 'État des lieux finalisé.');
    });
  });

  group('EdlFinalisationRecapDialog', () {
    final resume = buildEdlFinalisationResume(
      individuel: true,
      entree: true,
      locataires: ['Alice Martin'],
      immeuble: 'Colocation test',
      chambre: 'Chambre 1',
      loyer: 450,
      depotMois: 1,
      cautionMode: 'Chèque',
      avenantWindowDays: 30,
      avecGarant: false,
    );

    Future<({String? result, List<bool> drawCalls, bool done})> runDialog(
      WidgetTester tester, {
      required String? saved,
      required SignatureResultLike? drawn,
      required Future<void> Function(WidgetTester) interact,
    }) async {
      final drawCalls = <bool>[];
      String? result;
      var done = false;
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showEdlFinalisationRecapDialog(
                      ctx,
                      resume: resume,
                      loadSavedSignature: () async => saved,
                      drawSignature: (c, {required hasSaved}) async {
                        drawCalls.add(hasSaved);
                        return drawn == null
                            ? null
                            : (url: drawn.url, saveAsDefault: drawn.save);
                      },
                      signaturePreview: (ref) => Text('PREVIEW:$ref'),
                    );
                    done = true;
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await interact(tester);
      return (result: result, drawCalls: drawCalls, done: done);
    }

    testWidgets('affiche le récapitulatif et les conséquences', (t) async {
      await runDialog(
        t,
        saved: 'doc:signatures/u/a.png',
        drawn: null,
        interact: (t) async {
          expect(find.text("Finaliser et signer l'état des lieux"),
              findsOneWidget);
          expect(find.text('Alice Martin'), findsWidgets);
          expect(find.text(formatEuros(450)), findsOneWidget);
          expect(
            find.text("L'état des lieux sera verrouillé (plus de modification)."),
            findsOneWidget,
          );
          expect(find.textContaining('sera notifié(e) par e-mail'),
              findsOneWidget);
          expect(find.text('Annuler'), findsOneWidget);
          expect(find.text('Finaliser et signer'), findsOneWidget);
          await t.tap(find.text('Annuler'));
          await t.pumpAndSettle();
        },
      );
    });

    testWidgets('signature enregistrée : aperçu + utilisée sans pad',
        (t) async {
      final r = await runDialog(
        t,
        saved: 'doc:signatures/u/saved.png',
        drawn: null,
        interact: (t) async {
          expect(find.text('PREVIEW:doc:signatures/u/saved.png'),
              findsOneWidget);
          await t.tap(find.byKey(const ValueKey('recap-confirm')));
          await t.pumpAndSettle();
        },
      );
      expect(r.result, 'doc:signatures/u/saved.png');
      expect(r.drawCalls, isEmpty);
      expect(r.done, isTrue);
    });

    testWidgets('« Dessiner une autre » : pad hasSaved=true, aperçu remplacé',
        (t) async {
      final r = await runDialog(
        t,
        saved: 'doc:signatures/u/saved.png',
        drawn: (url: 'doc:signatures/u/tmp.png', save: false),
        interact: (t) async {
          await t.tap(find.byKey(const ValueKey('recap-draw-other')));
          await t.pumpAndSettle();
          expect(find.text('PREVIEW:doc:signatures/u/tmp.png'),
              findsOneWidget);
          expect(find.text('PREVIEW:doc:signatures/u/saved.png'),
              findsNothing);
          await t.tap(find.byKey(const ValueKey('recap-confirm')));
          await t.pumpAndSettle();
        },
      );
      expect(r.drawCalls, [true]);
      expect(r.result, 'doc:signatures/u/tmp.png');
    });

    testWidgets('aucune signature : le pad s\'ouvre une fois (hasSaved=false)',
        (t) async {
      final r = await runDialog(
        t,
        saved: null,
        drawn: (url: 'doc:signatures/u/new.png', save: true),
        interact: (t) async {
          expect(find.byKey(const ValueKey('recap-no-signature')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('recap-draw-other')), findsNothing);
          await t.tap(find.byKey(const ValueKey('recap-confirm')));
          await t.pumpAndSettle();
        },
      );
      expect(r.drawCalls, [false]);
      expect(r.result, 'doc:signatures/u/new.png');
    });

    testWidgets('aucune signature + pad annulé : le récap reste ouvert',
        (t) async {
      final r = await runDialog(
        t,
        saved: null,
        drawn: null,
        interact: (t) async {
          await t.tap(find.byKey(const ValueKey('recap-confirm')));
          await t.pumpAndSettle();
          expect(find.text("Finaliser et signer l'état des lieux"),
              findsOneWidget);
          await t.tap(find.text('Annuler'));
          await t.pumpAndSettle();
        },
      );
      expect(r.drawCalls, [false]);
      expect(r.result, isNull);
      expect(r.done, isTrue);
    });
  });

  group('showSignatureDialog — case « signature principale »', () {
    Future<void> open(WidgetTester t, {bool? initial}) async {
      await t.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () =>
                    showSignatureDialog(ctx, saveAsPrincipalInitial: initial),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    testWidgets('par défaut (autres appelants) : pas de case', (t) async {
      await open(t);
      expect(find.byKey(const ValueKey('signature-save-principal')),
          findsNothing);
    });

    testWidgets('initial=false : case décochée ; cochable', (t) async {
      await open(t, initial: false);
      final finder = find.byKey(const ValueKey('signature-save-principal'));
      expect(t.widget<CheckboxListTile>(finder).value, isFalse);
      await t.tap(finder);
      await t.pumpAndSettle();
      expect(t.widget<CheckboxListTile>(finder).value, isTrue);
    });

    testWidgets('initial=true : case cochée', (t) async {
      await open(t, initial: true);
      expect(
        t
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('signature-save-principal')))
            .value,
        isTrue,
      );
    });
  });
}

/// Résultat factice du pad (même forme que `SignatureResult`).
typedef SignatureResultLike = ({String url, bool save});
