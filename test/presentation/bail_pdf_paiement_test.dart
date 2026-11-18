import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/bail_paiement.dart';
import 'package:habitafrance/data/models/payment_methods.dart';
import 'package:habitafrance/presentation/widgets/comment_payer_card.dart';
import 'package:material_ui/material_ui.dart';

// Ticket W2-3 : « comment payer » (bail PDF art. 4.1/4.4 + carte du locataire).
// Helpers purs et widget à fonctions injectées : aucun réseau, aucun Supabase.

const _camille = PaymentMethods(
  userId: 'c',
  titulaireCompte: 'Camille Dubois',
  iban: 'FR76 3000 6000 0112 3456 7890 189',
  bic: 'agrifrpp',
);
const _bien = 'Résidence Les Tilleuls · Chambre Jardin';

void main() {
  group('IBAN / modèle', () {
    test('formaterIban groupe par 4', () {
      expect(
        PaymentMethods.formaterIban('fr7630006000011234567890189'),
        'FR76 3000 6000 0112 3456 7890 189',
      );
    });

    test('fromBailleurRow : la RPC ne renvoie pas user_id', () {
      final pm = PaymentMethods.fromBailleurRow({
        'titulaire_compte': 'Camille Dubois',
        'iban': 'FR7630006000011234567890189',
        'bic': null,
        'telephone_wero': null,
        'wero_actif': false,
        'email_paypal': null,
        'paypal_actif': false,
      }, userId: 'camille');
      expect(pm.userId, 'camille');
      expect(pm.iban, 'FR7630006000011234567890189');
      expect(pm.estVide, isFalse);
    });
  });

  group('sepaSafe', () {
    final autorise = RegExp(r"^[A-Za-z0-9 /\-?:().,'+]*$");

    test('accents retirés', () {
      expect(sepaSafe('Résidence Éléonore à Noël ç ñ ü'), 'Residence Eleonore a Noel c n u');
      expect(sepaSafe('œuvre Œdipe æon ß'), 'oeuvre OEdipe aeon ss');
    });

    test('tirets longs et point médian → « - »', () {
      expect(sepaSafe('A — B – C · D'), 'A - B - C - D');
      expect(sepaSafe('Saint-Pierre'), 'Saint-Pierre');
    });

    test("apostrophe courbe → ' ; le « ' » d'un nom est conservé", () {
      expect(sepaSafe('Jean D’Artagnan'), "Jean D'Artagnan");
      expect(sepaSafe("Patrick O'Brien"), "Patrick O'Brien");
    });

    test('caractères exotiques supprimés, espaces réduits', () {
      expect(sepaSafe('Loyer <mois> « 2026 » € #1 & co  !'), 'Loyer mois 2026 1 co');
      expect(sepaSafe('日本 Lucas 😀 Martin'), 'Lucas Martin');
      expect(sepaSafe('  a   b\n\tc '), 'a b c');
    });

    test('jeu SEPA conservé tel quel', () {
      const ok = "Ref 12/34 - a? b: (c). d, e's +f";
      expect(sepaSafe(ok), ok);
    });

    test('pas de « / » en tête ou en fin, « // » réduit', () {
      expect(sepaSafe('/abc//def/'), 'abc/def');
    });

    test('tronqué à 140 caractères, de préférence à une limite de mot', () {
      final long = List.filled(40, 'mot').join(' '); // 159 caractères
      final out = sepaSafe(long);
      expect(out.length, lessThanOrEqualTo(140));
      expect(out.endsWith('mot'), isTrue); // pas de mot coupé en deux
      expect(sepaSafe('x' * 300).length, 140); // pas d'espace : coupe sèche
      expect(sepaSafe('y' * 140), 'y' * 140);
    });

    test('toute référence produite est dans le jeu SEPA et ≤ 140', () {
      final refs = [
        referenceLoyer(
          nom: 'Éléonore D’Artagnan',
          bien: 'Résidence « Les Tilleuls » · Chambre n°1 – Étage',
          echeance: DateTime(2026, 12, 1),
        ),
        referenceDepot(nom: 'Lucas Martin', bien: _bien),
        referenceLoyer(nom: 'N' * 200, bien: _bien),
      ];
      for (final r in refs) {
        expect(autorise.hasMatch(r), isTrue, reason: r);
        expect(r.length, lessThanOrEqualTo(140), reason: r);
      }
      expect(refs.first, "Eleonore D'Artagnan - Residence Les Tilleuls - Chambre n 1 - Etage - Loyer decembre 2026");
    });
  });

  group('références de virement', () {
    test('loyer avec échéance', () {
      expect(
        referenceLoyer(
          nom: 'Lucas Martin',
          bien: _bien,
          echeance: DateTime(2026, 12, 1),
        ),
        'Lucas Martin - Residence Les Tilleuls - Chambre Jardin - Loyer decembre 2026',
      );
    });

    test('loyer sans échéance : marque de substitution (bail PDF)', () {
      expect(
        referenceLoyer(nom: 'Lucas Martin', bien: _bien),
        'Lucas Martin - Residence Les Tilleuls - Chambre Jardin - Loyer (mois AAAA)',
      );
    });

    test('dépôt de garantie ; nom ou bien absents ne laissent pas de trou', () {
      expect(
        referenceDepot(nom: 'Lucas Martin', bien: _bien),
        'Lucas Martin - Residence Les Tilleuls - Chambre Jardin - Depot de garantie',
      );
      expect(referenceDepot(nom: null, bien: ''), 'Depot de garantie');
    });

    test('bienLabel : bail location sans chambre', () {
      expect(bienLabel('Maison X', null), 'Maison X');
      expect(bienLabel('Maison X', ' '), 'Maison X');
      expect(bienLabel('Maison X', 'Chambre 1'), 'Maison X · Chambre 1');
    });
  });

  group('virementSentence (art. 4.1 / 4.4)', () {
    test('coordonnées complètes', () {
      expect(
        virementSentence(_camille, reference: 'REF'),
        'Paiement par virement SEPA au bénéfice de Camille Dubois, '
        'IBAN FR76 3000 6000 0112 3456 7890 189, BIC AGRIFRPP, '
        'avec la référence « REF ».',
      );
    });

    test('sans BIC : la mention est omise', () {
      final s = virementSentence(
        const PaymentMethods(
          userId: 'c',
          titulaireCompte: 'Camille Dubois',
          iban: 'FR7630006000011234567890189',
          bic: '  ',
        ),
        reference: 'REF',
      )!;
      expect(s, isNot(contains('BIC')));
      expect(s, contains('IBAN FR76 3000'));
    });

    test('sans titulaire : nom du bailleur, sinon « du bailleur »', () {
      const pm = PaymentMethods(userId: 'c', iban: 'FR7630006000011234567890189');
      expect(
        virementSentence(pm, reference: 'R', titulaireRepli: 'Camille Dubois'),
        contains('au bénéfice de Camille Dubois,'),
      );
      expect(
        virementSentence(pm, reference: 'R'),
        contains('au bénéfice du bailleur,'),
      );
    });

    test('rien d\'exploitable → null (le texte historique est conservé)', () {
      expect(virementSentence(null, reference: 'R'), isNull);
      expect(
        virementSentence(PaymentMethods.empty('c'), reference: 'R'),
        isNull,
      );
      // Wero/PayPal sans IBAN : pas de « virement SEPA ».
      expect(
        virementSentence(
          const PaymentMethods(
            userId: 'c',
            telephoneWero: '+33612345678',
            weroActif: true,
          ),
          reference: 'R',
        ),
        isNull,
      );
    });
  });

  group('art. 4.4 pour Lucas (EDL 4 local)', () {
    test('texte complet : virement + échéance du dépôt', () {
      final ref = referenceDepot(nom: 'Lucas Martin', bien: _bien);
      final virement = virementSentence(
        _camille,
        reference: ref,
        titulaireRepli: 'Camille Dubois',
      );
      final echeance = echeanceDepotSentence(dateFr(DateTime(2026, 12, 1)));
      // ignore: avoid_print
      print('ART 4.4 -> $virement $echeance');
      expect(
        virement,
        'Paiement par virement SEPA au bénéfice de Camille Dubois, '
        'IBAN FR76 3000 6000 0112 3456 7890 189, BIC AGRIFRPP, avec la '
        'référence « Lucas Martin - Residence Les Tilleuls - Chambre Jardin '
        '- Depot de garantie ».',
      );
      expect(echeance, 'Le dépôt de garantie est à verser au plus tard le 01/12/2026.');
    });

    test('sans date de début : avant la remise des clés', () {
      expect(
        echeanceDepotSentence(null),
        'Le dépôt de garantie est à verser avant la remise des clés.',
      );
      expect(echeanceDepotSentence('  '), contains('avant la remise des clés'));
    });
  });

  group('loyerRows : doublon HC / total', () {
    String fmt(double? v) => v != null ? '${v.toStringAsFixed(2)} €' : '—';

    test('sans charges : un seul montant (plus de doublon 420 € = 420 €)', () {
      final rows = loyerRows(loyer: 420, charges: 0, fmt: fmt);
      expect(rows, [('Loyer mensuel hors charges', '420.00 €')]);
    });

    test('avec charges fixes : HC, charges et total', () {
      final rows = loyerRows(loyer: 420, charges: 30, fmt: fmt);
      expect(rows.map((r) => r.$1), [
        'Loyer mensuel hors charges',
        'Charges mensuelles forfaitaires',
        'Loyer total mensuel (HC+charges)',
      ]);
      expect(rows.last.$2, '450.00 €');
    });

    test('loyer inconnu : pas de total', () {
      final rows = loyerRows(loyer: null, charges: 30, fmt: fmt);
      expect(rows.any((r) => r.$1.contains('total')), isFalse);
    });
  });

  group('BailPaiementInfo', () {
    test('référence du loyer : prochaine échéance, sinon début du bail', () {
      const base = BailPaiementInfo(
        edlId: 4,
        bien: _bien,
        locataireNom: 'Lucas Martin',
      );
      expect(base.refLoyer, endsWith('Loyer (mois AAAA)'));
      final avecDebut = BailPaiementInfo(
        edlId: 4,
        bien: _bien,
        locataireNom: 'Lucas Martin',
        debutBail: DateTime(2026, 12, 1),
      );
      expect(avecDebut.refLoyer, endsWith('Loyer decembre 2026'));
      expect(avecDebut.echeanceDepot, contains('01/12/2026'));
      final avecEcheance = BailPaiementInfo(
        edlId: 4,
        bien: _bien,
        debutBail: DateTime(2026, 12, 1),
        prochaineEcheance: DateTime(2027, 1, 1),
      );
      expect(avecEcheance.refLoyer, endsWith('Loyer janvier 2027'));
    });
  });

  group('CommentPayerCard', () {
    Future<void> pump(
      WidgetTester tester,
      List<BailPaiementInfo> infos, {
      List<String>? copies,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CommentPayerCard(
              infos: infos,
              onCopy: (ctx, label, value) async => copies?.add('$label=$value'),
            ),
          ),
        ),
      ),
    );

    BailPaiementInfo info({PaymentMethods? methods}) => BailPaiementInfo(
      edlId: 4,
      bien: _bien,
      locataireNom: 'Lucas Martin',
      signe: true,
      debutBail: DateTime(2026, 12, 1),
      methods: methods,
    );

    testWidgets('affiche titulaire, IBAN groupé, BIC, références, échéance', (
      tester,
    ) async {
      final copies = <String>[];
      await pump(tester, [info(methods: _camille)], copies: copies);
      expect(find.text('Comment payer ?'), findsOneWidget);
      expect(find.text('Camille Dubois'), findsOneWidget);
      expect(find.text('FR76 3000 6000 0112 3456 7890 189'), findsOneWidget);
      expect(find.text('AGRIFRPP'), findsOneWidget);
      expect(find.textContaining('- Depot de garantie'), findsOneWidget);
      expect(find.textContaining('- Loyer decembre 2026'), findsOneWidget);
      expect(find.textContaining('au plus tard le 01/12/2026'), findsOneWidget);
      expect(find.text('Copier'), findsNWidgets(5));

      // « Copier » de l'IBAN : valeur compacte, sans espaces.
      await tester.tap(find.text('Copier').at(1));
      expect(copies, ['IBAN=FR7630006000011234567890189']);
    });

    testWidgets('Wero / PayPal seulement s\'ils sont activés et renseignés', (
      tester,
    ) async {
      await pump(tester, [
        info(
          methods: const PaymentMethods(
            userId: 'c',
            iban: 'FR7630006000011234567890189',
            telephoneWero: '+33612345678',
            weroActif: true,
            emailPaypal: 'x@y.fr',
            paypalActif: false,
          ),
        ),
      ]);
      expect(find.text('+33612345678'), findsOneWidget);
      expect(find.text('x@y.fr'), findsNothing);
    });

    testWidgets('bailleur sans coordonnées : message clair, pas de crash', (
      tester,
    ) async {
      await pump(tester, [info()]);
      expect(
        find.textContaining("n'a pas encore renseigné ses coordonnées"),
        findsOneWidget,
      );
      expect(find.text('Copier'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('aucun bail : rien d\'affiché', (tester) async {
      await pump(tester, const []);
      expect(find.text('Comment payer ?'), findsNothing);
    });

    testWidgets('presse-papiers refusé : repli sur un dialogue sélectionnable', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            throw PlatformException(code: 'denied');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CommentPayerCard(infos: [info(methods: _camille)]),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Copier').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Fermer'), findsOneWidget);
    });
  });
}
