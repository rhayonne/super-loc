import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/messagerie/shared_dossier_block.dart';
import 'package:habitafrance/presentation/widgets/candidature_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _types = [
  DocumentTypeRef(code: 'piece_identite', label: 'Pièce d\'identité', categorie: 'locataire', ordre: 10),
  DocumentTypeRef(code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 20),
];

DocumentLocataire _doc(int id, String type) => DocumentLocataire(
      id: id, ownerId: 'u', typeCode: type, nomFichier: 'f$id.png',
      storagePath: 'coffre/u/$id.png', mime: 'image/png', taille: 1,
    );

Future<void> _pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(900, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump();
}

void main() {
  group('CandidatureDossierSection', () {
    testWidgets('désactivée par défaut : aucune sélection, rien de chargé', (t) async {
      var loads = 0;
      CandidatureSelection? last;
      await _pump(t, CandidatureDossierSection(
        locataireId: 'u',
        onChanged: (s) => last = s,
        loadTypes: () async { loads++; return _types; },
        loadDocs: (_) async => [_doc(1, 'rib')],
      ));
      expect(loads, 0);
      expect(last, isNull);
      expect(find.byKey(const ValueKey('candidature-doc-1')), findsNothing);
    });

    testWidgets('activée : résumé N/M, cases pré-cochées, décocher retire l\'id', (t) async {
      CandidatureSelection? last;
      await _pump(t, CandidatureDossierSection(
        locataireId: 'u',
        onChanged: (s) => last = s,
        loadTypes: () async => _types,
        loadDocs: (_) async => [_doc(1, 'rib'), _doc(2, 'piece_identite')],
      ));
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pump();
      await t.pump();
      expect(find.text('2/2 documents fournis'), findsOneWidget);
      expect(last!.enabled, isTrue);
      expect(last!.documentIds, unorderedEquals([1, 2]));
      await t.tap(find.byKey(const ValueKey('candidature-doc-1')));
      await t.pump();
      expect(last!.documentIds, [2]);
      // Désactiver : plus rien n'est partagé.
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pump();
      expect(last!.enabled, isFalse);
      expect(last!.documentIds, isEmpty);
    });

    testWidgets('dossier vide : propose « Compléter » puis recharge', (t) async {
      var docs = <DocumentLocataire>[];
      var opened = 0;
      await _pump(t, CandidatureDossierSection(
        locataireId: 'u',
        onChanged: (_) {},
        loadTypes: () async => _types,
        loadDocs: (_) async => docs,
        openDossier: (_) async { opened++; docs = [_doc(5, 'rib')]; },
      ));
      await t.tap(find.byKey(const ValueKey('candidature-switch')));
      await t.pump();
      await t.pump();
      expect(find.text('0/2 documents fournis'), findsOneWidget);
      expect(find.textContaining('Votre dossier est vide'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('candidature-completer')));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(opened, 1);
      expect(find.text('1/2 documents fournis'), findsOneWidget);
      expect(find.byKey(const ValueKey('candidature-doc-5')), findsOneWidget);
    });
  });

  group('SharedDossierBlock', () {
    CandidatureDocument cd(int id, int docId, String type) => CandidatureDocument(
        id: id, demandeId: 9, documentId: docId, document: _doc(docId, type));

    testWidgets('invisible quand rien n\'est partagé', (t) async {
      await _pump(t, SharedDossierBlock(
        demandeId: 9, load: (_) async => const [], loadTypes: () async => _types));
      await t.pump();
      expect(find.byKey(const ValueKey('dossier-partage')), findsNothing);
    });

    testWidgets('propriétaire : lecture seule (Voir, pas de Retirer)', (t) async {
      DocumentLocataire? vu;
      await _pump(t, SharedDossierBlock(
        demandeId: 9,
        load: (_) async => [cd(1, 1, 'rib')],
        loadTypes: () async => _types,
        view: (_, d) async => vu = d,
      ));
      await t.pump();
      await t.pump();
      expect(find.text('Dossier partagé (1)'), findsOneWidget);
      expect(find.text('RIB'), findsOneWidget);
      expect(find.text('Retirer'), findsNothing);
      expect(find.byKey(const ValueKey('dossier-retirer-tout')), findsNothing);
      await t.tap(find.byKey(const ValueKey('dossier-voir-1')));
      expect(vu?.id, 1);
    });

    testWidgets('locataire : retirer un document demande confirmation', (t) async {
      var items = [cd(1, 1, 'rib'), cd(2, 2, 'piece_identite')];
      final revoked = <int>[];
      await _pump(t, SharedDossierBlock(
        demandeId: 9,
        canRevoke: true,
        load: (_) async => items,
        loadTypes: () async => _types,
        revoke: (id) async { revoked.add(id); items = items.where((e) => e.id != id).toList(); },
        revokeAll: (d) async { items = []; },
      ));
      await t.pump();
      await t.pump();
      expect(find.text('Dossier partagé (2)'), findsOneWidget);
      // Le texte « pas de Repartager » est visible sous le bouton.
      expect(find.byKey(const ValueKey('dossier-repartager-info')), findsOneWidget);

      // Annuler : rien n'est retiré.
      await t.tap(find.byKey(const ValueKey('dossier-retirer-1')));
      await t.pumpAndSettle();
      expect(find.text('Retirer ce document ?'), findsOneWidget);
      expect(find.textContaining('nouvelle candidature'), findsWidgets);
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(revoked, isEmpty);

      // Confirmer : retiré.
      await t.tap(find.byKey(const ValueKey('dossier-retirer-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('dossier-confirmer-retrait')));
      await t.pumpAndSettle();
      expect(revoked, [1]);
      expect(find.text('Dossier partagé (1)'), findsOneWidget);
    });

    testWidgets('un seul document : pas de « Retirer » par ligne, seulement « Retirer l\'accès » confirmé', (t) async {
      var items = [cd(1, 1, 'rib')];
      var allFor = -1;
      await _pump(t, SharedDossierBlock(
        demandeId: 9,
        canRevoke: true,
        load: (_) async => items,
        loadTypes: () async => _types,
        revokeAll: (d) async { allFor = d; items = []; },
      ));
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('dossier-retirer-1')), findsNothing);
      expect(find.text('Retirer'), findsNothing);

      await t.tap(find.byKey(const ValueKey('dossier-retirer-tout')));
      await t.pumpAndSettle();
      expect(allFor, -1, reason: 'rien avant la confirmation');
      await t.tap(find.byKey(const ValueKey('dossier-confirmer-retrait')));
      await t.pumpAndSettle();
      expect(allFor, 9);
      expect(find.byKey(const ValueKey('dossier-partage')), findsNothing);
    });

    testWidgets('type inconnu : repli sur le nom de fichier SANS préfixe scaled_', (t) async {
      final doc = DocumentLocataire.fromMap({
        'id': 7, 'owner_id': 'u', 'type_code': 'inconnu',
        'nom_fichier': 'scaled_IMG_42.jpg', 'storage_path': 'p', 'mime': 'image/jpeg',
      });
      await _pump(t, SharedDossierBlock(
        demandeId: 9,
        load: (_) async => [CandidatureDocument(id: 1, demandeId: 9, documentId: 7, document: doc)],
        loadTypes: () async => _types,
      ));
      await t.pump();
      await t.pump();
      expect(find.text('IMG_42.jpg'), findsOneWidget);
      expect(find.textContaining('scaled_'), findsNothing);
    });
  });
}
