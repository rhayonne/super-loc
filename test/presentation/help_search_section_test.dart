import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/help_index.dart';
import 'package:habitafrance/presentation/widgets/help_search_section.dart';

Widget _wrap(Widget child) =>
    MaterialApp(home: Scaffold(body: SizedBox(height: 700, child: child)));

void main() {
  testWidgets('affiche « Aide », le chemin et navigue si la destination existe',
      (tester) async {
    HelpDestination? went;
    await tester.pumpWidget(_wrap(SearchResultsWithHelp(
      query: 'résilier',
      navigable: const {HelpDestination.edlEntree},
      onNavigate: (d) => went = d,
      child: const Center(child: Text('RESULTATS BIENS')),
    )));
    expect(find.text('Aide'), findsOneWidget);
    expect(find.text('Rompre le bail'), findsOneWidget);
    expect(find.textContaining('Où trouver : État des lieux'), findsOneWidget);
    expect(find.text('RESULTATS BIENS'), findsOneWidget);
    await tester.tap(find.text('Rompre le bail'));
    expect(went, HelpDestination.edlEntree);
  });

  testWidgets('sans destination navigable : texte seul, aucun tap', (tester) async {
    HelpDestination? went;
    await tester.pumpWidget(_wrap(SearchResultsWithHelp(
      query: 'résilier',
      onNavigate: (d) => went = d,
      child: const SizedBox(),
    )));
    expect(find.textContaining('Où trouver :'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
    await tester.tap(find.text('Rompre le bail'));
    expect(went, isNull);
  });

  testWidgets('aucune correspondance : seul le child est rendu', (tester) async {
    await tester.pumpWidget(_wrap(const SearchResultsWithHelp(
      query: 'zzzxqj',
      child: Text('SEUL'),
    )));
    expect(find.text('Aide'), findsNothing);
    expect(find.text('SEUL'), findsOneWidget);
  });

  testWidgets('profil propriétaire : « résilier » → « Rompre le bail » cliquable',
      (tester) async {
    HelpDestination? went;
    await tester.pumpWidget(_wrap(SearchResultsWithHelp(
      query: 'résilier',
      navigable: kProprietaireHelpDestinations,
      onNavigate: (d) => went = d,
      child: const SizedBox(),
    )));
    expect(find.text('Rompre le bail'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsWidgets);
    await tester.tap(find.text('Rompre le bail'));
    expect(went, HelpDestination.edlEntree);
  });

  group('SearchNoResultsNotice', () {
    testWidgets('aucune réponse « Aide » : affiche « Aucun résultat »',
        (tester) async {
      await tester.pumpWidget(_wrap(const SearchNoResultsNotice(query: 'zzzxqj')));
      expect(find.text('Aucun résultat pour « zzzxqj »'), findsOneWidget);
    });

    testWidgets('une réponse « Aide » existe : le message se tait',
        (tester) async {
      await tester.pumpWidget(_wrap(const SearchNoResultsNotice(query: 'résilier')));
      expect(find.textContaining('Aucun résultat'), findsNothing);
    });

    testWidgets('page complète : « Aide » + zone vide sans contradiction',
        (tester) async {
      await tester.pumpWidget(_wrap(const SearchResultsWithHelp(
        query: 'résilier',
        child: SearchNoResultsNotice(query: 'résilier'),
      )));
      expect(find.text('Aide'), findsOneWidget);
      expect(find.textContaining('Aucun résultat'), findsNothing);
    });
  });

  group('shouldCloseDrawerForHelp (tiroir de la sidebar, écran étroit)', () {
    test('tiroir ouvert + réponse « Aide » : on le ferme', () {
      expect(shouldCloseDrawerForHelp(drawerOpen: true, query: 'résilier'),
          isTrue);
    });
    test('tiroir fermé, requête vide ou sans réponse : on ne touche à rien',
        () {
      expect(shouldCloseDrawerForHelp(drawerOpen: false, query: 'résilier'),
          isFalse);
      expect(shouldCloseDrawerForHelp(drawerOpen: true, query: ''), isFalse);
      expect(shouldCloseDrawerForHelp(drawerOpen: true, query: 'zzzxqj'),
          isFalse);
    });
  });
}
