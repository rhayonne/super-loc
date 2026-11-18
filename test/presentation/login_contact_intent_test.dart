import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

UsersClient _user(String code) => UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'a@b.fr',
      typeUserRef: UserTypeRef(id: 1, code: code, label: code),
    );

Future<GlobalKey<NavigatorState>> _app(WidgetTester t) async {
  final key = GlobalKey<NavigatorState>();
  await t.pumpWidget(MaterialApp(
    navigatorKey: key,
    routes: {
      '/': (_) => const Scaffold(body: Text('ACCUEIL')),
      '/inscription-locataire': (_) => const Scaffold(body: Text('INSCRIPTION')),
    },
    onGenerateRoute: (s) => s.name == '/chambre'
        ? MaterialPageRoute<void>(
            builder: (_) {
              final a = ChambreRouteArgs.from(s.arguments)!;
              return Scaffold(
                body: Text('FICHE ${a.chambreId} reprise=${a.resumeContact}'),
              );
            },
          )
        : null,
  ));
  return key;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ContactIntentStore.viewing = null;
  });

  group('resumeContactIntent', () {
    testWidgets('locataire : rouvre la fiche de la chambre et explique',
        (t) async {
      final key = await _app(t);
      await ContactIntentStore.save(
        const ContactIntent(chambreId: 42, label: 'Chambre bleue'),
      );
      await resumeContactIntent(key.currentState!,
          loadProfile: () async => _user('locataire'));
      await t.pumpAndSettle();
      // La fiche est ouverte AVEC la demande de reprise du pop-up de contact.
      expect(find.text('FICHE 42 reprise=true'), findsOneWidget);
      expect(find.textContaining('Chambre bleue'), findsOneWidget);
      // Consommation unique : rien ne reste à rejouer.
      expect(await ContactIntentStore.peek(), isNull);
    });

    testWidgets('propriétaire : intention jetée, aucune navigation',
        (t) async {
      final key = await _app(t);
      await ContactIntentStore.save(const ContactIntent(chambreId: 42));
      await resumeContactIntent(key.currentState!,
          loadProfile: () async => _user('proprietaire'));
      await t.pumpAndSettle();
      expect(find.text('ACCUEIL'), findsOneWidget);
      expect(find.textContaining('FICHE'), findsNothing);
      expect(await ContactIntentStore.peek(), isNull);
    });

    testWidgets('sans intention : ne charge même pas le profil', (t) async {
      final key = await _app(t);
      var charges = 0;
      await resumeContactIntent(key.currentState!, loadProfile: () async {
        charges++;
        return _user('locataire');
      });
      expect(charges, 0);
      expect(find.text('ACCUEIL'), findsOneWidget);
    });
  });

  group('showConnexionDialog : mémorisation avant « S\'inscrire »', () {
    Future<void> openAndPickLocataire(
      WidgetTester t, {
      required bool stayOnPage,
      ContactIntent? explicite,
    }) async {
      t.view.physicalSize = const Size(900, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        routes: {
          '/inscription-locataire': (_) =>
              const Scaffold(body: Text('INSCRIPTION')),
        },
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showConnexionDialog(
                ctx,
                stayOnPage: stayOnPage,
                contactIntent: explicite,
              ),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('Ouvrir'));
      await t.pumpAndSettle();
      await t.tap(find.text("Pas encore de compte ? S'inscrire"));
      await t.pumpAndSettle();
      await t.tap(find.text('LOCATAIRE'));
      await t.pumpAndSettle();
    }

    testWidgets('contexte « contacter » : l\'annonce affichée est mémorisée',
        (t) async {
      ContactIntentStore.viewing =
          const ContactIntent(chambreId: 9, label: 'Chambre 9');
      await openAndPickLocataire(t, stayOnPage: true);
      expect(find.text('INSCRIPTION'), findsOneWidget);
      expect((await ContactIntentStore.peek())?.chambreId, 9);
    });

    testWidgets('intention explicite prioritaire sur l\'annonce affichée',
        (t) async {
      ContactIntentStore.viewing = const ContactIntent(chambreId: 9);
      await openAndPickLocataire(t,
          stayOnPage: true, explicite: const ContactIntent(chambreId: 5));
      expect((await ContactIntentStore.peek())?.chambreId, 5);
    });

    testWidgets('connexion « ordinaire » (hors contact) : rien n\'est mémorisé',
        (t) async {
      ContactIntentStore.viewing = const ContactIntent(chambreId: 9);
      await openAndPickLocataire(t, stayOnPage: false);
      expect(find.text('INSCRIPTION'), findsOneWidget);
      expect(await ContactIntentStore.peek(), isNull);
    });
  });

  group('LoginCard (M12/M13)', () {
    Future<void> pump(WidgetTester t) async {
      t.view.physicalSize = const Size(600, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: const LoginCard())),
      ));
    }

    testWidgets('afficher / masquer le mot de passe', (t) async {
      await pump(t);
      bool obscure() => t
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere((f) => f.autofillHints?.contains(AutofillHints.password) ?? false)
          .obscureText;
      expect(obscure(), isTrue);
      await t.tap(find.byTooltip('Afficher le mot de passe'));
      await t.pump();
      expect(obscure(), isFalse);
      expect(find.byTooltip('Masquer le mot de passe'), findsOneWidget);
    });

    testWidgets('mot de passe court : plus de règle de longueur à la connexion',
        (t) async {
      await pump(t);
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'a@b.fr');
      await t.enterText(fields.at(1), 'abc');
      await t.tap(find.text('Se connecter'));
      await t.pump();
      expect(find.text('6 caractères minimum'), findsNothing);
    });

    testWidgets('F6 : plus de points en placeholder, l\'erreur disparaît en tapant',
        (t) async {
      await pump(t);
      expect(find.text('••••••••'), findsNothing);
      final fields = find.byType(TextField);
      await t.enterText(fields.at(0), 'a@b.fr');
      await t.tap(find.text('Se connecter'));
      await t.pump();
      expect(find.text('Champ obligatoire'), findsOneWidget);
      await t.enterText(fields.at(1), 'x');
      await t.pump();
      expect(find.text('Champ obligatoire'), findsNothing);
    });
  });
}
