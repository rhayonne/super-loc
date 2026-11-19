import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/edl_locataire_empty_state.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(900, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: w)),
  ));
}

void main() {
  testWidgets('état vide : une phrase de contexte, pas de jargon juridique', (t) async {
    await _pump(t, const EdlLocataireEmptyState());
    expect(find.text('Aucun état des lieux enregistré.'), findsOneWidget);
    expect(
      find.text("Votre état des lieux d'entrée apparaîtra ici dès que votre "
          "propriétaire l'aura créé."),
      findsOneWidget,
    );
    expect(find.textContaining('eIDAS'), findsNothing);
  });

  testWidgets('bloc juridique replié par défaut, déplié au clic', (t) async {
    await _pump(t, const SignatureNoticeAccordion());
    expect(find.text('En savoir plus sur la signature électronique'), findsOneWidget);
    // Replié : le texte juridique n'est pas affiché.
    expect(find.textContaining('eIDAS'), findsNothing);
    await t.tap(find.text('En savoir plus sur la signature électronique'));
    await t.pumpAndSettle();
    expect(find.textContaining('eIDAS'), findsOneWidget);
    expect(find.textContaining('SHA-256'), findsOneWidget);
  });
}
