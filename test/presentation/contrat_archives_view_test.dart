import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/contrat_archive.dart';
import 'package:habitafrance/presentation/archives/contrat_archives_view.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';

ContratArchive archive({bool bailSigne = true}) => ContratArchive.fromMap({
      'id': 1,
      'edl_entree_id': 4,
      'edl_sortie_id': 9,
      'proprietaire_id': 'p1',
      'locataire_id': 'l1',
      'archived_at': '2026-11-17T10:00:00Z',
      'snapshot': {
        'type_bail': 'individuel',
        'proprietaire': {'nom': 'Camille D.'},
        'preneurs': [
          {'nom': 'Lucas M.'}
        ],
        'immeuble': {'nom': 'Résidence'},
        'chambre': {'nom': 'Ch 1'},
        'loyer': 450,
      },
      'documents': {
        'bail': {'signe': bailSigne}
      },
    });

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('liste vide : message dédié', (t) async {
    await t.pumpWidget(host(ContratArchivesView(loader: () async => [], currentUserId: 'l1')));
    await t.pumpAndSettle();
    expect(find.text('Aucun contrat archivé'), findsOneWidget);
  });

  testWidgets('locataire : voit le bailleur, le selo et 3 boutons Document', (t) async {
    await t.pumpWidget(host(ContratArchivesView(
        loader: () async => [archive()], currentUserId: 'l1')));
    await t.pumpAndSettle();
    expect(find.text('Résidence · Ch 1'), findsOneWidget);
    expect(find.text('Archive — non modifiable'), findsOneWidget);
    expect(find.textContaining('Bailleur : Camille D.'), findsOneWidget);
    expect(find.byType(DocumentPdfButton), findsNWidgets(3));
  });

  testWidgets('propriétaire : voit le locataire ; sans bail signé pas de bouton Bail', (t) async {
    await t.pumpWidget(host(ContratArchivesView(
        loader: () async => [archive(bailSigne: false)], currentUserId: 'p1')));
    await t.pumpAndSettle();
    expect(find.textContaining('Locataire : Lucas M.'), findsOneWidget);
    expect(find.byType(DocumentPdfButton), findsNWidgets(2));
    expect(find.text('Bail'), findsNothing);
  });

  testWidgets('ArchiveCard : clic sur un document appelle onOpen (lecture seule)', (t) async {
    ArchiveDocument? opened;
    await t.pumpWidget(host(SingleChildScrollView(
      child: ArchiveCard(
          archive: archive(), isProprietaire: false, onOpen: (d) => opened = d),
    )));
    await t.tap(find.text('EDL de sortie'));
    expect(opened, ArchiveDocument.edlSortie);
  });

  testWidgets('erreur de chargement : message lisible, jamais le détail brut',
      (t) async {
    await t.pumpWidget(host(ContratArchivesView(
        loader: () async => throw Exception('boom'), currentUserId: 'l1')));
    await t.pumpAndSettle();
    expect(find.textContaining('boom'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.text('Impossible de charger cette page.'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
  });

  testWidgets('« Réessayer » relance réellement le chargement', (t) async {
    var appels = 0;
    await t.pumpWidget(host(ContratArchivesView(
        loader: () async {
          appels++;
          if (appels == 1) throw Exception('boom');
          return [archive()];
        },
        currentUserId: 'l1')));
    await t.pumpAndSettle();
    expect(find.text('Réessayer'), findsOneWidget);

    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();

    expect(appels, 2);
    expect(find.text('Réessayer'), findsNothing);
    expect(find.text('Résidence · Ch 1'), findsOneWidget);
  });
}
