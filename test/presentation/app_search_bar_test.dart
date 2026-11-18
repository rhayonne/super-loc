import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/app_search_bar.dart';
import 'package:material_ui/material_ui.dart';

// Flèche « ← » orpheline de l'accueil : au rechargement de /profile sans
// session, la pile est ['/', '/profile'] et l'AppBar ajoutait un BackButton
// implicite (canPop vrai) qui ramenait au même accueil.
void main() {
  Widget page({Widget? leading}) => Scaffold(
        appBar: AppSearchBar(
          listCache: const [],
          isExpanded: false,
          onTap: () {},
          onSearch: (_) {},
          leading: leading,
          loggedInOverride: false,
        ),
        body: const SizedBox.shrink(),
      );

  testWidgets('pile avec une route dessous : pas de flèche « ← » sur l\'accueil',
      (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final navKey = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: page()));
    // Seconde route empilée sous le même accueil (comme ['/', '/profile']).
    navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page()));
    await t.pumpAndSettle();
    await t.pump();
    // canPop est bien vrai (c'est le piège) …
    final ctx = t.element(find.byType(AppSearchBar).last);
    expect(Navigator.canPop(ctx), isTrue);
    // … mais aucune flèche n'est affichée.
    expect(find.byType(BackButton), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('leading explicite (menu mobile) conservé', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: page(leading: const Icon(Icons.menu)),
    ));
    await t.pump();
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });
}
