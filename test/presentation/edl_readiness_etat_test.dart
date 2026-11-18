import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_document_editor.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_etat_usure.dart';
import 'package:habitafrance/presentation/widgets/edl_confirmations.dart';
import 'package:habitafrance/presentation/widgets/edl_finalisation_recap.dart';
import 'package:habitafrance/utils/currency.dart';

EdlLigne _l(int id, String nom, {String? etat, int sectionId = 1}) =>
    EdlLigne(id: id, sectionId: sectionId, equipement: nom, etatUsure: etat);

EdlSection _s(int id, String nom, List<EdlLigne> lignes) => EdlSection(
  id: id,
  etatDesLieuxId: 10,
  nom: nom,
  lignes: lignes,
);

Map<String, String> _asMap(EdlFinalisationResume r) => {
  for (final l in r.lines) l.label: l.value,
};

void main() {
  group('lignesSansEtatParSection (pur)', () {
    test('compte null ET vide, ignore les sections complètes ou sans ligne', () {
      final m = lignesSansEtatParSection([
        _s(1, 'SEJOUR', [
          _l(1, 'SOL'),
          _l(2, 'MUR', etat: ''),
          _l(3, 'PLAFOND', etat: '  '),
          _l(4, 'PORTE', etat: 'B'),
        ]),
        _s(2, 'CUISINE', [_l(5, 'EVIER', etat: 'U', sectionId: 2)]),
        _s(3, 'BALCON', const []),
        _s(4, 'WC', [_l(6, 'CUVETTE', sectionId: 4)]),
      ]);
      expect(m.map((e) => e.section), ['SEJOUR', 'WC']);
      expect(m[0].sansEtat, 3);
      expect(m[0].total, 4);
      expect(m[1].sansEtat, 1);
      expect(totalSansEtat(m), 4);
    });

    test('rien ne manque → liste vide, pas d’avertissement', () {
      final m = lignesSansEtatParSection([
        _s(1, 'SEJOUR', [_l(1, 'SOL', etat: 'N')]),
      ]);
      expect(m, isEmpty);
      expect(edlEtatsManquantsAvertissement(m), isNull);
      expect(edlEtatsManquantsMessageLocataire(m), isNull);
    });

    test('117 lignes réparties : total exact (cas E2E)', () {
      final sections = [
        for (var i = 0; i < 9; i++)
          _s(i + 1, 'PIECE $i', [
            for (var j = 0; j < 13; j++) _l(i * 100 + j, 'L$j', sectionId: i + 1),
          ]),
      ];
      expect(totalSansEtat(lignesSansEtatParSection(sections)), 117);
    });
  });

  group('textes d’avertissement', () {
    test('singulier / pluriel', () {
      expect(
        edlEtatsManquantsAvertissement(const [
          EdlEtatManquant(section: 'SEJOUR', sansEtat: 1, total: 5),
        ]),
        '1 ligne sans état dans SEJOUR (1) — elle apparaîtra « — » dans le '
        'document signé.',
      );
      expect(
        edlEtatsManquantsAvertissement(const [
          EdlEtatManquant(section: 'SEJOUR', sansEtat: 4, total: 5),
          EdlEtatManquant(section: 'CUISINE', sansEtat: 2, total: 5),
        ]),
        '6 lignes sans état dans SEJOUR (4), CUISINE (2) — elles apparaîtront '
        '« — » dans le document signé.',
      );
    });

    test('liste de pièces tronquée à 3 + « et N autres »', () {
      final msg = edlEtatsManquantsAvertissement([
        for (final n in ['A', 'B', 'C', 'D', 'E'])
          EdlEtatManquant(section: n, sansEtat: 1, total: 1),
      ])!;
      expect(msg, contains('A (1), B (1), C (1) et 2 autres'));
      expect(msg, isNot(contains('D (1)')));
    });

    test('message locataire', () {
      final msg = edlEtatsManquantsMessageLocataire(const [
        EdlEtatManquant(section: 'SEJOUR', sansEtat: 3, total: 3),
      ])!;
      expect(
        msg,
        startsWith("Certaines pièces n'ont pas été renseignées par le "
            'propriétaire'),
      );
      expect(msg, contains('3 lignes'));
      expect(msg, contains('SEJOUR (3)'));
    });
  });

  group('withLigneRemplacee (pur)', () {
    test('remplace la ligne par id sans muter l’entrée', () {
      final avant = [
        _s(1, 'SEJOUR', [_l(1, 'SOL'), _l(2, 'MUR')]),
        _s(2, 'CUISINE', [_l(3, 'EVIER', sectionId: 2)]),
      ];
      final apres = withLigneRemplacee(avant, _l(2, 'MUR', etat: 'B'));
      expect(apres[0].lignes[1].etatUsure, 'B');
      expect(apres[0].lignes[0].etatUsure, isNull);
      expect(avant[0].lignes[1].etatUsure, isNull);
      expect(identical(apres[1], avant[1]), isTrue);
      expect(totalSansEtat(lignesSansEtatParSection(apres)), 2);
    });

    test('id inconnu ou null : inchangé', () {
      final avant = [
        _s(1, 'SEJOUR', [_l(1, 'SOL')]),
      ];
      final apres = withLigneRemplacee(avant, _l(99, 'X', etat: 'B'));
      expect(apres.single.lignes.single.etatUsure, isNull);
      expect(identical(apres.single, avant.single), isTrue);
      expect(
        withLigneRemplacee(avant, const EdlLigne(sectionId: 1, equipement: 'Y'))
            .single
            .lignes
            .single
            .etatUsure,
        isNull,
      );
    });
  });

  group('lecture seule : relevés / clés / caution (purs)', () {
    test('relevé : index, unité, état, n° de série ; champs vides omis', () {
      const r = EdlReleve(
        etatDesLieuxId: 1,
        categorie: ReleveCategorie.electrique,
        numeroSerie: '123',
        valeurIndex: 12345.0,
        unite: 'KW',
        etatUsure: 'B',
        fonctionnement: 'OK',
        observations: '  ',
      );
      final t = edlReleveSubtitle(r);
      expect(t, contains('Relevé compteur électrique'));
      expect(t, contains('N° 123'));
      expect(t, contains('Index 12345 KW'));
      expect(t, contains('Bon état'));
      expect(t, contains('OK'));
      expect(t, isNot(contains('12345.0')));
      expect(t, isNot(contains('null')));
    });

    test('relevé : index décimal en virgule', () {
      const r = EdlReleve(
        etatDesLieuxId: 1,
        categorie: ReleveCategorie.eauGaz,
        valeurIndex: 12.5,
        unite: 'M3',
      );
      expect(edlReleveSubtitle(r), contains('Index 12,5 M3'));
    });

    test('clé : « x2 · remise ce jour · date »', () {
      final c = EdlCle(
        etatDesLieuxId: 1,
        typeCle: 'Clé chambre',
        nombre: 2,
        remiseCeJour: true,
        dateRemise: DateTime(2026, 11, 16),
        commentaire: 'badge inclus',
      );
      expect(
        edlCleSubtitle(c),
        'x2 · remise ce jour · 16/11/2026 · badge inclus',
      );
    });

    test('caution : mode + coordonnées, jamais « null »', () {
      expect(edlCautionLabel(null, null), isNull);
      expect(edlCautionLabel('Espèces', null), 'Espèces');
      expect(
        edlCautionLabel('Virement (SEPA)', {'iban': 'FR76 1234'}),
        'Virement (SEPA) — IBAN : FR76 1234',
      );
      expect(
        edlCautionLabel('Chèque', {'banque': 'BNP', 'numero': '', 'titulaire': 'A'}),
        'Chèque — Banque : BNP, Titulaire : A',
      );
    });
  });

  group('buildEdlFinalisationResume — avertissements / vue locataire', () {
    test('par défaut : aucune alerte, ligne Garant inchangée', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: ['A'],
        immeuble: 'I',
        chambre: 'C',
        avecGarant: true,
      );
      expect(r.warnings, isEmpty);
      expect(_asMap(r)['Garant'], 'Avec garant');
      expect(_asMap(r).containsKey('Loyer à verser à'), isFalse);
    });

    test('récapitulatif locataire : loyer, dépôt, durée, dates, garant, payer', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: true,
        locataires: ['Alice'],
        immeuble: 'Colocation',
        chambre: 'Chambre 1',
        loyer: 450,
        depotMois: 1,
        dateDebut: DateTime(2026, 12, 1),
        dateFin: DateTime(2027, 11, 30),
        dureeMois: 12,
        cautionMode: edlCautionLabel('Virement (SEPA)', {'iban': 'FR76 0000'}),
        avenantWindowDays: 30,
        avecGarant: true,
        garantNoms: ['Paul Martin', 'Anne Martin'],
        beneficiaire: 'Bailleur SARL',
      );
      final m = _asMap(r);
      expect(m['Loyer mensuel'], formatEuros(450));
      expect(m['Loyer à verser à'], 'Bailleur SARL');
      expect(m['Dépôt de garantie'], contains(formatEuros(450)));
      expect(m['Début du bail'], '01/12/2026');
      expect(m['Fin du bail'], '30/11/2027 (12 mois)');
      expect(m['Règlement de la caution'], contains('IBAN : FR76 0000'));
      expect(m["Fenêtre d'avenant"], '30 jours');
      expect(m['Garant'], 'Avec garant : Paul Martin et Anne Martin');
    });

    test('avertissements transmis tels quels', () {
      final r = buildEdlFinalisationResume(
        individuel: true,
        entree: false,
        locataires: ['A'],
        immeuble: 'I',
        chambre: 'C',
        avertissements: ['3 lignes sans état dans X (3) — …'],
      );
      expect(r.warnings, hasLength(1));
    });
  });

  group('widgets', () {
    Future<void> pumpApp(WidgetTester tester, Widget child) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
      );
    }

    testWidgets('le récapitulatif de finalisation affiche l’alerte non bloquante',
        (t) async {
      await t.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final resume = buildEdlFinalisationResume(
        individuel: true,
        entree: false,
        locataires: ['Alice'],
        immeuble: 'I',
        chambre: 'C',
        avertissements: [
          edlEtatsManquantsAvertissement(const [
            EdlEtatManquant(section: 'SEJOUR', sansEtat: 117, total: 117),
          ])!,
        ],
      );
      String? result = 'pas-ferme';
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showEdlFinalisationRecapDialog(
                    ctx,
                    resume: resume,
                    loadSavedSignature: () async => 'doc:signatures/u/a.png',
                    signaturePreview: (r) => Text('PREVIEW:$r'),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-warning-0')), findsOneWidget);
      expect(find.textContaining('117 lignes sans état dans SEJOUR'),
          findsOneWidget);
      // Non bloquant : « Finaliser et signer » reste actif.
      await t.tap(find.byKey(const ValueKey('recap-confirm')));
      await t.pumpAndSettle();
      expect(result, 'doc:signatures/u/a.png');
    });

    testWidgets('bandeau locataire : visible seulement s’il manque des états',
        (t) async {
      await pumpApp(
        t,
        const EdlEtatsManquantsBanner(
          manquants: [EdlEtatManquant(section: 'SEJOUR', sansEtat: 2, total: 6)],
        ),
      );
      expect(find.byKey(const ValueKey('etats-manquants-banner')),
          findsOneWidget);
      expect(
        find.textContaining(
          "Certaines pièces n'ont pas été renseignées par le propriétaire",
        ),
        findsOneWidget,
      );

      await pumpApp(t, const EdlEtatsManquantsBanner(manquants: []));
      expect(find.byKey(const ValueKey('etats-manquants-banner')),
          findsNothing);
    });

    testWidgets('confirmation de signature : annuler / continuer', (t) async {
      bool? res;
      await t.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async => res =
                    await showConfirmSignerAvecEtatsManquants(ctx, const [
                  EdlEtatManquant(section: 'WC', sansEtat: 1, total: 1),
                ]),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('signer-etats-revenir')));
      await t.pumpAndSettle();
      expect(res, isFalse);

      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('signer-etats-continuer')));
      await t.pumpAndSettle();
      expect(res, isTrue);
    });

    testWidgets('rien ne manque : pas de boîte, signature directe', (t) async {
      bool? res;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async =>
                    res = await showConfirmSignerAvecEtatsManquants(ctx, const []),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(res, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('délier un garant : confirmation obligatoire', (t) async {
      bool? res;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async => res = await showConfirmUnlinkGarant(
                  ctx,
                  garantNom: 'Paul Martin',
                  avecGarant: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.textContaining('Paul Martin'), findsOneWidget);
      expect(find.textContaining('ne pourra pas être signé'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('unlink-garant-annuler')));
      await t.pumpAndSettle();
      expect(res, isFalse);

      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('unlink-garant-confirmer')));
      await t.pumpAndSettle();
      expect(res, isTrue);
    });

    group('EdlLignesTable — « Tout en bon état »', () {
      Widget table({
        required bool readOnly,
        required EdlSection section,
        Future<void> Function(EdlSection)? onMarkAllBon,
      }) => EdlLignesTable(
        section: section,
        readOnly: readOnly,
        onAddLigne: () {},
        onSaveLigne: (_) async {},
        onDeleteLigne: (_) {},
        onMarkAllBon: onMarkAllBon,
      );

      final section = _s(7, 'SEJOUR', [
        _l(1, 'SOL', sectionId: 7),
        _l(2, 'MUR', sectionId: 7, etat: 'U'),
        _l(3, 'PLAFOND', sectionId: 7),
      ]);

      testWidgets('compteur, légende, confirmation puis un seul appel groupé',
          (t) async {
        final appels = <EdlSection>[];
        await pumpApp(
          t,
          table(
            readOnly: false,
            section: section,
            onMarkAllBon: (s) async => appels.add(s),
          ),
        );
        expect(find.byKey(const ValueKey('etat-legende')), findsOneWidget);
        expect(find.text("2 lignes sans état d'usure"), findsOneWidget);

        await t.tap(find.byKey(const ValueKey('tout-bon-etat')));
        await t.pumpAndSettle();
        expect(find.textContaining('2 lignes sans état dans « SEJOUR »'),
            findsOneWidget);

        // Annuler : rien n'est appelé.
        await t.tap(find.byKey(const ValueKey('bon-etat-annuler')));
        await t.pumpAndSettle();
        expect(appels, isEmpty);

        // Confirmer : UN appel, avec la section (le datasource ne touche que
        // les lignes sans état, filtre côté serveur).
        await t.tap(find.byKey(const ValueKey('tout-bon-etat')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('bon-etat-confirmer')));
        await t.pumpAndSettle();
        expect(appels, hasLength(1));
        expect(appels.single.id, 7);
      });

      testWidgets('lecture seule : pas d’action, la légende reste', (t) async {
        await pumpApp(
          t,
          table(
            readOnly: true,
            section: section,
            onMarkAllBon: (_) async {},
          ),
        );
        expect(find.byKey(const ValueKey('tout-bon-etat')), findsNothing);
        expect(find.byKey(const ValueKey('etat-legende')), findsOneWidget);
        expect(find.text("2 lignes sans état d'usure"), findsOneWidget);
      });

      testWidgets('tout est renseigné : bouton désactivé', (t) async {
        await pumpApp(
          t,
          table(
            readOnly: false,
            section: _s(8, 'CUISINE', [_l(1, 'EVIER', etat: 'B', sectionId: 8)]),
            onMarkAllBon: (_) async {},
          ),
        );
        final btn = t.widget<OutlinedButton>(
          find.byKey(const ValueKey('tout-bon-etat')),
        );
        expect(btn.onPressed, isNull);
        expect(find.text("Tous les états d'usure sont renseignés."),
            findsOneWidget);
      });

      testWidgets('sans callback : aucune action proposée', (t) async {
        await pumpApp(t, table(readOnly: false, section: section));
        expect(find.byKey(const ValueKey('tout-bon-etat')), findsNothing);
      });
    });
  });
}
