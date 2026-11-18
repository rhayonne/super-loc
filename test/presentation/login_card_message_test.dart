import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))),
  );
}

void main() {
  const msg = 'Connectez-vous ou créez un compte pour contacter le propriétaire.';

  testWidgets('message d\'explication affiché sur le formulaire de connexion',
      (tester) async {
    await _pump(tester, const LoginCard(message: msg));
    expect(find.text(msg), findsOneWidget);
    expect(find.text("Pas encore de compte ? S'inscrire"), findsOneWidget);
  });

  testWidgets('le message reste visible sur le choix d\'inscription',
      (tester) async {
    await _pump(tester, const LoginCard(message: msg));
    await tester.tap(find.text("Pas encore de compte ? S'inscrire"));
    await tester.pump();
    expect(find.text(msg), findsOneWidget);
    expect(find.text('LOCATAIRE'), findsOneWidget);
  });

  testWidgets('sans message : aucun bandeau', (tester) async {
    await _pump(tester, const LoginCard());
    expect(find.text(msg), findsNothing);
  });

  testWidgets('autofill : e-mail (username) + mot de passe dans un même groupe',
      (tester) async {
    await _pump(tester, const LoginCard());
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    final email = fields.firstWhere(
      (f) => f.keyboardType == TextInputType.emailAddress,
    );
    final password = fields.firstWhere((f) => f.obscureText);
    expect(email.autofillHints, contains(AutofillHints.username));
    expect(email.autofillHints, contains(AutofillHints.email));
    expect(password.autofillHints, [AutofillHints.password]);
    // Les deux champs partagent le même AutofillGroup.
    final group = find.byType(AutofillGroup);
    expect(group, findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.byType(TextField)),
      findsNWidgets(2),
    );
  });
}
