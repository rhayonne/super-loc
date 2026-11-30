import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/my_app.dart'
    show appLocalizationsDelegates, appSupportedLocales;
import 'package:habitafrance/presentation/users/locataires/creer_compte_locataire_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/creer_compte_proprietaire_page.dart';
import 'package:habitafrance/presentation/users/signup_messages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:responsive_framework/responsive_framework.dart';

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: appSupportedLocales,
      builder: (context, child) => ResponsiveBreakpoints.builder(
        child: child!,
        breakpoints: const [
          Breakpoint(start: 0, end: 450, name: MOBILE),
          Breakpoint(start: 451, end: 1024, name: TABLET),
          Breakpoint(start: 1025, end: double.infinity, name: DESKTOP),
        ],
      ),
      home: page,
    ),
  );
}

void main() {
  group('Inscription locataire', () {
    testWidgets('nouveau backend : AUCUN champ mot de passe', (tester) async {
      await _pump(tester, const CrierCompteLocatairePage(askPassword: false));
      expect(find.text('Nom complet'), findsOneWidget);
      expect(find.text('Mot de passe'), findsNothing);
      expect(find.text('Confirmer le mot de passe'), findsNothing);
      expect(find.textContaining('choisirez votre mot de passe'), findsOneWidget);
    });

    testWidgets('Supabase : les champs mot de passe restent', (tester) async {
      await _pump(tester, const CrierCompteLocatairePage(askPassword: true));
      expect(find.text('Mot de passe'), findsOneWidget);
      expect(find.text('Confirmer le mot de passe'), findsOneWidget);
    });
  });

  group('Inscription propriétaire', () {
    testWidgets('nouveau backend : AUCUN champ mot de passe, le message reste',
        (tester) async {
      await _pump(tester, const CrierCompteProprietairePage(askPassword: false));
      expect(find.text('Mot de passe'), findsNothing);
      expect(find.text('Confirmer le mot de passe'), findsNothing);
      expect(find.text('Message (facultatif)'), findsOneWidget);
    });

    testWidgets('Supabase : champs mot de passe présents', (tester) async {
      await _pump(tester, const CrierCompteProprietairePage(askPassword: true));
      expect(find.text('Mot de passe'), findsOneWidget);
    });
  });

  group('signupSuccessContent — réponse neutre', () {
    test('nouveau backend : ne dit JAMAIS si l\'adresse était déjà inscrite',
        () {
      for (final prop in [false, true]) {
        final t = signupSuccessContent(ownBackend: true, proprietaire: prop);
        expect(t, isNot(contains('déjà')));
        expect(t, isNot(contains('existe')));
        expect(t, contains('mot de passe'));
        expect(t, contains('e-mail'));
      }
    });

    test('propriétaire : mentionne l\'activation par un administrateur', () {
      expect(
        signupSuccessContent(ownBackend: true, proprietaire: true),
        contains('administrateur'),
      );
      expect(
        signupSuccessContent(ownBackend: true, proprietaire: false),
        isNot(contains('administrateur')),
      );
    });

    test('retour à l\'annonce mémorisée', () {
      expect(
        signupSuccessContent(
          ownBackend: true,
          proprietaire: false,
          retourAnnonce: true,
        ),
        contains('annonce'),
      );
    });

    test('Supabase : texte historique conservé', () {
      expect(
        signupSuccessContent(ownBackend: false, proprietaire: false),
        contains('Un e-mail de confirmation a été envoyé'),
      );
    });
  });
}
