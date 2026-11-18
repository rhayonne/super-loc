import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';

void main() {
  testWidgets('affiche un message lisible et relance au clic', (tester) async {
    var relances = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppErrorState(
          error: StateError('detail technique interne'),
          onRetry: () => relances++,
        ),
      ),
    ));
    expect(find.text('Impossible de charger cette page.'), findsOneWidget);
    expect(find.textContaining('detail technique'), findsNothing);
    expect(find.text('Réessayer'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    expect(relances, 1);
  });

  testWidgets('sans onRetry : pas de bouton', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AppErrorState(error: Exception('x'))),
    ));
    expect(find.text('Réessayer'), findsNothing);
  });
}
