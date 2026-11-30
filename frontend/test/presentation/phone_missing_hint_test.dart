import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/phone_missing_hint.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget w) => tester.pumpWidget(
  MaterialApp(home: Scaffold(body: Center(child: w))),
);

void main() {
  testWidgets('téléphone vide : invite à l\'ajouter, bouton « Ajouter »',
      (tester) async {
    var ajoute = 0;
    await _pump(
      tester,
      PhoneMissingHint(phone: '', onAdd: () => ajoute++),
    );
    expect(find.textContaining('Ajoutez votre numéro de téléphone'), findsOneWidget);
    await tester.tap(find.text('Ajouter'));
    expect(ajoute, 1);
  });

  testWidgets('téléphone absent (null) ou blanc : aussi', (tester) async {
    await _pump(tester, const PhoneMissingHint(phone: null));
    expect(find.textContaining('Ajoutez votre numéro'), findsOneWidget);
    await _pump(tester, const PhoneMissingHint(phone: '   '));
    expect(find.textContaining('Ajoutez votre numéro'), findsOneWidget);
  });

  testWidgets('téléphone renseigné : rien du tout', (tester) async {
    await _pump(tester, const PhoneMissingHint(phone: '+33612345678'));
    expect(find.textContaining('Ajoutez votre numéro'), findsNothing);
    expect(find.byType(SizedBox), findsWidgets); // shrink
  });

  testWidgets('pas de bouton quand on est déjà en édition (onAdd nul)',
      (tester) async {
    await _pump(tester, const PhoneMissingHint(phone: ''));
    expect(find.text('Ajouter'), findsNothing);
  });
}
