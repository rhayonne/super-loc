import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/contact_dialog.dart';
import 'package:material_ui/material_ui.dart';

UsersClient _profile() => UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'loc@exemple.fr',
      fullName: 'Camille Test',
    );

/// Ouvre le dialogue réel (public) avec un `send` simulé. Renvoie le résultat
/// du `showDialog` via [outcomes].
Future<void> _open(
  WidgetTester tester, {
  required Future<void> Function(String, List<int>) send,
  required List<ContactOutcome?> outcomes,
}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              outcomes.add(await showDialog<ContactOutcome>(
                context: context,
                builder: (_) => ContactDialog(
                  profile: _profile(),
                  immeubleId: 1,
                  immeubleName: 'Résidence Test',
                  chambreName: 'Chambre 1',
                  send: send,
                  loadProprioNom: (_) async => 'Paul Bailleur',
                  loadTypes: () async => const [],
                  loadDocs: (_) async => const [],
                ),
              ));
            },
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
}

Finder get _champ => find.byType(TextField);
Finder get _envoyer => find.text('Envoyer');

void main() {
  testWidgets('« Envoyer » désactivé et expliqué tant que le message est vide',
      (t) async {
    await _open(t, send: (_, _) async {}, outcomes: []);
    expect(find.text('Écrivez un message pour activer « Envoyer ».'),
        findsOneWidget);
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    expect(find.text('Écrivez un message pour activer « Envoyer ».'),
        findsNothing);
  });

  testWidgets('échec : le dialogue reste ouvert, texte conservé, erreur en ligne',
      (t) async {
    final outcomes = <ContactOutcome?>[];
    var appels = 0;
    await _open(t, outcomes: outcomes, send: (_, _) async {
      appels++;
      throw Exception('socketexception: connection refused');
    });
    await t.enterText(_champ, 'Je suis intéressé par la chambre');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();

    expect(appels, 1);
    expect(outcomes, isEmpty, reason: 'le dialogue ne doit pas se fermer');
    expect(find.byKey(const ValueKey('contact-error')), findsOneWidget);
    expect(find.textContaining('Connexion impossible'), findsOneWidget);
    // Le jargon technique ne fuit pas.
    expect(find.textContaining('socketexception'), findsNothing);
    final tf = t.widget<TextField>(_champ);
    expect(tf.controller!.text, 'Je suis intéressé par la chambre');
    expect(tf.enabled, isTrue, reason: 'on peut corriger / réessayer');
  });

  testWidgets('échec puis réessai réussi : ferme avec « sent »', (t) async {
    final outcomes = <ContactOutcome?>[];
    var appels = 0;
    await _open(t, outcomes: outcomes, send: (_, _) async {
      appels++;
      if (appels == 1) throw Exception('connection');
    });
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('contact-error')), findsOneWidget);
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(appels, 2);
    expect(outcomes, [ContactOutcome.sent]);
    expect(find.byType(ContactDialog), findsNothing);
  });

  testWidgets('échec de partage du dossier : ferme (le message est parti)',
      (t) async {
    final outcomes = <ContactOutcome?>[];
    await _open(t, outcomes: outcomes, send: (_, _) async {
      throw CandidatureShareException(1, 'x');
    });
    await t.enterText(_champ, 'Bonjour');
    await t.pump();
    await t.tap(_envoyer);
    await t.pumpAndSettle();
    expect(outcomes, [ContactOutcome.sentWithoutShare]);
  });
}
