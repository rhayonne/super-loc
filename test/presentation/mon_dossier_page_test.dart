import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/users/locataires/mon_dossier_page.dart';
import 'package:habitafrance/presentation/widgets/dossier_locataire_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _types = [
  DocumentTypeRef(code: 'piece_identite', label: 'Pièce d\'identité', categorie: 'locataire', ordre: 10),
  DocumentTypeRef(code: 'rib', label: 'RIB', categorie: 'locataire', ordre: 20),
  DocumentTypeRef(code: 'garant_piece', label: 'Pièce du garant', categorie: 'garant', ordre: 110),
];

DocumentLocataire _doc(int id, String type, {int? garant}) => DocumentLocataire(
      id: id,
      ownerId: 'u1',
      typeCode: type,
      garantId: garant,
      nomFichier: 'fichier$id.png',
      storagePath: 'coffre/u1/$id.png',
      mime: 'image/png',
      taille: 10,
    );

Future<void> _pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(900, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('affiche Fourni / À fournir et le compteur', (t) async {
    await _pump(
      t,
      MonDossierPage(
        loadTypes: () async => _types,
        loadDocs: () async => [_doc(1, 'rib')],
        loadGarants: () async => {},
      ),
    );
    expect(find.text('Fourni'), findsOneWidget);
    expect(find.text('À fournir'), findsOneWidget);
    expect(find.text('fichier1.png'), findsOneWidget);
    expect(find.textContaining('1 / 2 fournis'), findsOneWidget);
    // Fourni (type « un seul fichier ») → « Remplacer », pas « Ajouter »
    expect(find.text('Remplacer'), findsOneWidget);
    expect(find.text('Ajouter'), findsOneWidget);
  });

  testWidgets('un garant ajoute ses propres cases', (t) async {
    await _pump(
      t,
      MonDossierPage(
        loadTypes: () async => _types,
        loadDocs: () async => const [],
        loadGarants: () async => {5: 'Alice Martin'},
      ),
    );
    expect(find.text('Garant : Alice Martin'), findsOneWidget);
    expect(find.textContaining('Pièce du garant'), findsOneWidget);
  });

  testWidgets('envoi : appelle upload avec le type et le fichier choisi', (t) async {
    DocumentTypeRef? type;
    String? name;
    await _pump(
      t,
      MonDossierPage(
        loadTypes: () async => _types,
        loadDocs: () async => const [],
        loadGarants: () async => {},
        pick: (_) async => (bytes: Uint8List.fromList([1, 2, 3]), name: 'id.png'),
        upload: (tp, g, f) async {
          type = tp;
          name = f.name;
        },
      ),
    );
    await t.tap(find.text('Ajouter').first);
    await t.pump();
    await t.pump();
    expect(type?.code, 'piece_identite');
    expect(name, 'id.png');
  });

  testWidgets('format refusé : pas d\'envoi, message', (t) async {
    var called = false;
    await _pump(
      t,
      MonDossierPage(
        loadTypes: () async => _types,
        loadDocs: () async => const [],
        loadGarants: () async => {},
        pick: (_) async => (bytes: Uint8List.fromList([1]), name: 'virus.exe'),
        upload: (_, _, _) async => called = true,
      ),
    );
    await t.tap(find.text('Ajouter').first);
    await t.pump();
    await t.pump();
    expect(called, isFalse);
    expect(find.textContaining('Format non accepté'), findsOneWidget);
  });

  testWidgets('suppression : confirmation puis delete', (t) async {
    DocumentLocataire? deleted;
    await _pump(
      t,
      MonDossierPage(
        loadTypes: () async => _types,
        loadDocs: () async => [_doc(1, 'rib')],
        loadGarants: () async => {},
        delete: (d) async => deleted = d,
      ),
    );
    await t.tap(find.byTooltip('Supprimer'));
    await t.pumpAndSettle();
    expect(find.text('Supprimer ce document ?'), findsOneWidget);
    await t.tap(find.text('Supprimer').last);
    await t.pumpAndSettle();
    expect(deleted?.id, 1);
  });

  testWidgets('vue bailleur : lecture seule, que les documents fournis', (t) async {
    await _pump(
      t,
      DossierLocataireView(
        locataireId: 'u1',
        locataireNom: 'Lucas',
        loadTypes: () async => _types,
        loadDocs: (_) async => [_doc(1, 'rib')],
      ),
    );
    await t.pump();
    expect(find.text('Dossier de Lucas'), findsOneWidget);
    expect(find.text('fichier1.png'), findsOneWidget);
    expect(find.text('À fournir'), findsNothing);
    expect(find.byTooltip('Supprimer'), findsNothing);
    expect(find.text('Ajouter'), findsNothing);
    expect(find.text('Remplacer'), findsNothing);
  });

  testWidgets('vue bailleur : rien d\'accessible → message explicite', (t) async {
    await _pump(
      t,
      DossierLocataireView(
        locataireId: 'u1',
        loadTypes: () async => _types,
        loadDocs: (_) async => const [],
      ),
    );
    await t.pump();
    expect(find.textContaining('Aucun document accessible'), findsOneWidget);
  });
}
