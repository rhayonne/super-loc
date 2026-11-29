import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_preview_page.dart';
import 'package:habitafrance/presentation/widgets/bail_signature_flow.dart';
import 'package:material_ui/material_ui.dart';

// Ticket S2-20 / W2-7 : « Signer » ouvre l'aperçu du bail et n'enregistre la
// signature qu'APRÈS « Confirmer ma signature ». Sans Supabase : les accès
// réseau sont remplacés par les paramètres `…Override` du flux.

EtatDesLieuxModel _edl({bool locataireSigne = false}) => EtatDesLieuxModel(
      id: 7,
      proprietaireId: 'p',
      immeubleId: 1,
      typeBail: 'location',
      typeEdl: 'entree',
      dateEtatLieux: DateTime(2026, 11, 1),
      situation: SituationEdl.finalise,
      locataireAccepte: true,
      createdAt: DateTime(2026, 11, 1),
      partie: PartieEdl.commune,
      bailLocataireSignatureUrl: locataireSigne ? 'doc:l.png' : null,
    );

class _Probe {
  int previews = 0;
  final saves = <(int, String, String)>[];
  int outcomes = 0;
  EtatDesLieuxModel? result;
  bool done = false;
}

Future<_Probe> _run(
  WidgetTester tester, {
  required bool? previewAnswer,
  String role = 'locataire',
  bool alreadySigned = false,
}) async {
  final probe = _Probe();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            probe.result = await ensureBailSignature(
              context,
              _edl(locataireSigne: alreadySigned),
              role: role,
              savedSignatureOverride: () async => 'doc:saved.png',
              previewOverride: (c, e) async {
                probe.previews++;
                return previewAnswer;
              },
              saveOverride: (id, r, url) async => probe.saves.add((id, r, url)),
              outcomeOverride: (c, id, r) async => probe.outcomes++,
              reloadOverride: (id) async => _edl(locataireSigne: true),
            );
            probe.done = true;
          },
          child: const Text('go'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return probe;
}

void main() {
  group('bailJustSigned (pas de réouverture du PDF après signature)', () {
    test('signature tout juste posée → true', () {
      expect(
        bailJustSigned(
          before: _edl(),
          after: _edl(locataireSigne: true),
          role: 'locataire',
        ),
        isTrue,
      );
    });
    test('déjà signé avant → false (consultation normale)', () {
      expect(
        bailJustSigned(
          before: _edl(locataireSigne: true),
          after: _edl(locataireSigne: true),
          role: 'locataire',
        ),
        isFalse,
      );
    });
    test('« Continuer sans signer » (EDL inchangé) ou annulé → false', () {
      expect(
        bailJustSigned(before: _edl(), after: _edl(), role: 'locataire'),
        isFalse,
      );
      expect(
        bailJustSigned(before: _edl(), after: null, role: 'locataire'),
        isFalse,
      );
    });
    test('la signature de l\'autre rôle ne compte pas', () {
      expect(
        bailJustSigned(
          before: _edl(),
          after: _edl(locataireSigne: true),
          role: 'proprietaire',
        ),
        isFalse,
      );
    });
  });

  testWidgets('Signer + Annuler dans l\'aperçu : RIEN n\'est enregistré',
      (tester) async {
    final probe = await _run(tester, previewAnswer: false);
    expect(find.text('Bail non signé'), findsOneWidget);
    await tester.tap(find.text('Signer'));
    await tester.pumpAndSettle();

    expect(probe.previews, 1, reason: "l'aperçu doit s'ouvrir avant d'écrire");
    expect(probe.saves, isEmpty);
    expect(probe.outcomes, 0);
    expect(probe.done, isTrue);
    expect(probe.result, isNull, reason: 'annulé → null');
  });

  testWidgets('Signer + retour système (null) : RIEN n\'est enregistré',
      (tester) async {
    final probe = await _run(tester, previewAnswer: null);
    await tester.tap(find.text('Signer'));
    await tester.pumpAndSettle();
    expect(probe.saves, isEmpty);
    expect(probe.result, isNull);
  });

  testWidgets('Signer + Confirmer : une seule écriture, avec la bonne signature',
      (tester) async {
    final probe = await _run(tester, previewAnswer: true);
    await tester.tap(find.text('Signer'));
    await tester.pumpAndSettle();

    expect(probe.previews, 1);
    expect(probe.saves, [(7, 'locataire', 'doc:saved.png')]);
    expect(probe.outcomes, 1);
    expect(probe.result?.bailSignedBy('locataire'), isTrue);
  });

  testWidgets('« Continuer sans signer » : ni aperçu de signature ni écriture',
      (tester) async {
    final probe = await _run(tester, previewAnswer: true);
    await tester.tap(find.text('Continuer sans signer'));
    await tester.pumpAndSettle();
    expect(probe.previews, 0);
    expect(probe.saves, isEmpty);
    expect(probe.result, isNotNull);
  });

  testWidgets('bail déjà signé par ce rôle : aucun dialogue, aucune écriture',
      (tester) async {
    final probe = await _run(tester, previewAnswer: true, alreadySigned: true);
    expect(find.text('Bail non signé'), findsNothing);
    expect(probe.previews, 0);
    expect(probe.saves, isEmpty);
    expect(probe.result, isNotNull);
  });

  group('BailSignatureConfirmBar', () {
    Future<void> pump(WidgetTester t,
        {required bool canConfirm,
        required VoidCallback onConfirm,
        required VoidCallback onCancel}) {
      return t.pumpWidget(MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BailSignatureConfirmBar(
            canConfirm: canConfirm,
            onConfirm: onConfirm,
            onCancel: onCancel,
          ),
        ),
      ));
    }

    testWidgets('Confirmer / Annuler déclenchent leur callback', (t) async {
      var ok = 0, ko = 0;
      await pump(t, canConfirm: true, onConfirm: () => ok++, onCancel: () => ko++);
      await t.tap(find.text('Annuler'));
      expect((ok, ko), (0, 1));
      await t.tap(find.text('Confirmer ma signature'));
      expect((ok, ko), (1, 1));
    });

    testWidgets('garant manquant : « Confirmer » désactivé', (t) async {
      var ok = 0;
      await pump(t, canConfirm: false, onConfirm: () => ok++, onCancel: () {});
      await t.tap(find.text('Confirmer ma signature'), warnIfMissed: false);
      expect(ok, 0);
    });
  });
}
