import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/my_app.dart'
    show isFailedRecoveryCodeExchange;
import 'package:habitafrance/presentation/users/locataires/completer_inscription_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/presentation/reset_password_page.dart';
import 'package:habitafrance/presentation/widgets/change_password_section.dart';
import 'package:habitafrance/presentation/widgets/forgot_password_form.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(700, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))),
  );
}

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  group('PasswordRules', () {
    test('minimum 8 caractères', () {
      expect(PasswordRules.validateNew(''), isNotNull);
      expect(PasswordRules.validateNew('1234567'), contains('8 caractères'));
      expect(PasswordRules.validateNew('12345678'), isNull);
    });

    test('confirmation identique', () {
      expect(PasswordRules.validateConfirmation('', 'abcdefgh'), isNotNull);
      expect(
        PasswordRules.validateConfirmation('abcdefgX', 'abcdefgh'),
        contains('ne correspondent pas'),
      );
      expect(PasswordRules.validateConfirmation('abcdefgh', 'abcdefgh'), isNull);
    });
  });

  group('Connexion : « Mot de passe oublié ? »', () {
    testWidgets('le lien est visible et ouvre le formulaire', (tester) async {
      await _pump(tester, const LoginCard());
      expect(find.text('Mot de passe oublié ?'), findsOneWidget);
      await tester.tap(find.text('Mot de passe oublié ?'));
      await tester.pump();
      expect(find.text('Envoyer le lien'), findsOneWidget);
      expect(find.text('Retour à la connexion'), findsOneWidget);
    });

    testWidgets("l'e-mail déjà saisi est prérempli", (tester) async {
      await _pump(tester, const LoginCard());
      await tester.enterText(
        find.widgetWithText(TextField, 'nom@exemple.fr').first,
        'jean@exemple.fr',
      );
      await tester.tap(find.text('Mot de passe oublié ?'));
      await tester.pump();
      expect(find.text('jean@exemple.fr'), findsOneWidget);
      // Retour : l'e-mail est conservé dans le formulaire de connexion.
      await tester.tap(find.text('Retour à la connexion'));
      await tester.pump();
      expect(find.text('jean@exemple.fr'), findsOneWidget);
      expect(find.text('Se connecter'), findsOneWidget);
    });

    testWidgets('startWithForgotPassword ouvre directement le formulaire',
        (tester) async {
      await _pump(tester, const LoginCard(startWithForgotPassword: true));
      expect(find.text('Envoyer le lien'), findsOneWidget);
    });
  });

  group('ForgotPasswordForm', () {
    testWidgets('e-mail invalide : rien n\'est envoyé', (tester) async {
      var calls = 0;
      await _pump(
        tester,
        ForgotPasswordForm(
          onBack: () {},
          sender: (e) async {
            calls++;
            return const PasswordResult.success(
              PasswordService.neutralResetMessage,
            );
          },
        ),
      );
      await tester.enterText(find.byType(TextField), 'pas-un-email');
      await tester.tap(find.text('Envoyer le lien'));
      await tester.pump();
      expect(calls, 0);
      expect(find.text('Adresse e-mail invalide'), findsOneWidget);
    });

    testWidgets('message neutre identique quel que soit le compte',
        (tester) async {
      final seen = <String>[];
      for (final email in ['existe@exemple.fr', 'inconnu@exemple.fr']) {
        await _pump(
          tester,
          ForgotPasswordForm(
            key: ValueKey(email),
            onBack: () {},
            sender: (e) async {
              seen.add(e);
              return const PasswordResult.success(
                PasswordService.neutralResetMessage,
              );
            },
          ),
        );
        await tester.enterText(find.byType(TextField), email);
        await tester.tap(find.text('Envoyer le lien'));
        await tester.pump();
        await tester.pump();
        expect(find.text(PasswordService.neutralResetMessage), findsOneWidget);
      }
      expect(seen, ['existe@exemple.fr', 'inconnu@exemple.fr']);
      expect(
        PasswordService.neutralResetMessage,
        "Si un compte existe pour cette adresse, un e-mail vient d'être envoyé. "
        'Ouvrez le lien reçu dans ce navigateur.',
      );
    });

    testWidgets('limite de débit : message clair, formulaire conservé',
        (tester) async {
      await _pump(
        tester,
        ForgotPasswordForm(
          onBack: () {},
          sender: (e) async => const PasswordResult.failure(
            'Trop de demandes. Patientez quelques minutes avant de réessayer.',
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'a@exemple.fr');
      await tester.tap(find.text('Envoyer le lien'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Trop de demandes'), findsOneWidget);
      expect(find.text('Envoyer le lien'), findsOneWidget);
    });
  });

  group('ResetPasswordPage', () {
    Future<void> pumpPage(
      WidgetTester tester, {
      bool hasSession = true,
      Future<PasswordResult> Function(String)? updater,
      VoidCallback? onDone,
    }) async {
      tester.view.physicalSize = const Size(700, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: ResetPasswordPage(
            hasSession: () => hasSession,
            updater: updater,
            onDone: onDone,
          ),
        ),
      );
    }

    testWidgets(
        "l'erreur « au moins 8 caractères » disparaît dès que la saisie est valide",
        (tester) async {
      await pumpPage(tester);
      await tester.enterText(_field('Nouveau mot de passe'), 'court');
      await tester.pump();
      expect(find.textContaining('au moins 8 caractères'), findsWidgets);
      await tester.enterText(_field('Nouveau mot de passe'), 'assezlongmdp');
      await tester.pump();
      // Seule la règle d'aide (hint) reste ; plus aucune ERREUR de champ.
      expect(
        find.text('Le mot de passe doit contenir au moins 8 caractères.'),
        findsNothing,
      );
    });

    testWidgets('la règle est affichée avant la saisie', (tester) async {
      await pumpPage(tester);
      expect(find.text('Choisir un nouveau mot de passe'), findsOneWidget);
      expect(find.text(PasswordRules.hint), findsOneWidget);
    });

    testWidgets('moins de 8 caractères / confirmation différente',
        (tester) async {
      var calls = 0;
      await pumpPage(tester, updater: (p) async {
        calls++;
        return const PasswordResult.success('ok');
      });
      await tester.enterText(_field('Nouveau mot de passe'), 'court');
      await tester.enterText(_field('Confirmer le mot de passe'), 'court');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      expect(
        find.text('Le mot de passe doit contenir au moins 8 caractères.'),
        findsOneWidget,
      );
      expect(calls, 0);

      await tester.enterText(_field('Nouveau mot de passe'), 'longenough1');
      await tester.enterText(_field('Confirmer le mot de passe'), 'autrechose1');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      expect(
        find.text('Les deux mots de passe ne correspondent pas.'),
        findsOneWidget,
      );
      expect(calls, 0);
    });

    testWidgets('succès : applique le mot de passe puis continue',
        (tester) async {
      String? sent;
      var done = false;
      await pumpPage(
        tester,
        updater: (p) async {
          sent = p;
          return const PasswordResult.success('ok');
        },
        onDone: () => done = true,
      );
      await tester.enterText(_field('Nouveau mot de passe'), 'longenough1');
      await tester.enterText(_field('Confirmer le mot de passe'), 'longenough1');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(sent, 'longenough1');
      expect(find.text('Mot de passe modifié'), findsOneWidget);
      await tester.tap(find.text('Continuer'));
      expect(done, isTrue);
    });

    testWidgets('sans session : « Lien expiré ou déjà utilisé »',
        (tester) async {
      await pumpPage(tester, hasSession: false);
      expect(find.text('Lien expiré ou déjà utilisé'), findsOneWidget);
      expect(find.text('Mot de passe oublié'), findsOneWidget);
      expect(find.text('Enregistrer le mot de passe'), findsNothing);
    });

    testWidgets('session périmée détectée à l\'envoi → écran « expiré »',
        (tester) async {
      await pumpPage(
        tester,
        updater: (p) async => const PasswordResult.failure(
          'Lien expiré ou déjà utilisé.',
          sessionExpired: true,
        ),
      );
      await tester.enterText(_field('Nouveau mot de passe'), 'longenough1');
      await tester.enterText(_field('Confirmer le mot de passe'), 'longenough1');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Lien expiré ou déjà utilisé'), findsOneWidget);
    });
  });

  group('ResetPasswordPage — premier mot de passe après confirmation (E6)', () {
    Future<void> pumpFirst(
      WidgetTester tester, {
      bool hasSession = true,
      bool expired = false,
      Future<PasswordResult> Function(String)? updater,
      VoidCallback? onDone,
    }) async {
      tester.view.physicalSize = const Size(700, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: ResetPasswordPage(
            firstPassword: true,
            expired: expired,
            hasSession: () => hasSession,
            updater: updater,
            onDone: onDone,
          ),
        ),
      );
    }

    testWidgets('titre « Choisir mon mot de passe » + règle avant la saisie',
        (tester) async {
      await pumpFirst(tester);
      expect(find.text('Choisir mon mot de passe'), findsOneWidget);
      expect(find.text('Choisir un nouveau mot de passe'), findsNothing);
      expect(find.text(PasswordRules.hint), findsOneWidget);
      expect(find.textContaining('e-mail est confirmée'), findsOneWidget);
      expect(_field('Mot de passe'), findsOneWidget);
    });

    testWidgets('succès : « Votre compte est prêt » puis Continuer',
        (tester) async {
      String? sent;
      var done = false;
      await pumpFirst(
        tester,
        updater: (p) async {
          sent = p;
          return const PasswordResult.success('ok');
        },
        onDone: () => done = true,
      );
      await tester.enterText(_field('Mot de passe'), 'longenough1');
      await tester.enterText(_field('Confirmer le mot de passe'), 'longenough1');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(sent, 'longenough1');
      expect(find.text('Votre compte est prêt'), findsOneWidget);
      expect(find.text('Mot de passe modifié'), findsNothing);
      await tester.tap(find.text('Continuer'));
      expect(done, isTrue);
    });

    testWidgets('la même règle de 8 caractères s\'applique', (tester) async {
      var calls = 0;
      await pumpFirst(tester, updater: (p) async {
        calls++;
        return const PasswordResult.success('ok');
      });
      await tester.enterText(_field('Mot de passe'), 'court');
      await tester.enterText(_field('Confirmer le mot de passe'), 'court');
      await tester.tap(find.text('Enregistrer le mot de passe'));
      await tester.pump();
      expect(find.textContaining('au moins 8 caractères'), findsWidgets);
      expect(calls, 0);
    });

    testWidgets('sans session limitée : expiré, avec la sortie « Mot de passe '
        'oublié » expliquée', (tester) async {
      await pumpFirst(tester, hasSession: false);
      expect(find.text('Lien expiré ou déjà utilisé'), findsOneWidget);
      expect(find.textContaining('Mot de passe oublié'), findsWidgets);
      expect(find.textContaining('confirmation'), findsWidgets);
    });
  });

  group('expiredLinkText — lien de confirmation', () {
    test('ne parle ni d\'invitation ni de réinitialisation', () {
      final t = expiredLinkText(firstPassword: true);
      expect(t, contains('confirmation'));
      expect(t, contains('Mot de passe oublié'));
      expect(t, isNot(contains('invité')));
    });
  });

  group('ChangePasswordSection', () {
    testWidgets('validations puis appel avec ancien + nouveau', (tester) async {
      final calls = <(String, String)>[];
      await _pump(
        tester,
        ChangePasswordSection(
          changer: ({required current, required next}) async {
            calls.add((current, next));
            return const PasswordResult.success(PasswordService.changedMessage);
          },
        ),
      );
      expect(find.textContaining(PasswordRules.hint), findsOneWidget);

      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      expect(
        find.text('Veuillez saisir votre mot de passe actuel.'),
        findsOneWidget,
      );
      expect(calls, isEmpty);

      await tester.enterText(_field('Mot de passe actuel'), 'ancienmdp');
      await tester.enterText(_field('Nouveau mot de passe'), 'court');
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'court',
      );
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      expect(
        find.text('Le mot de passe doit contenir au moins 8 caractères.'),
        findsOneWidget,
      );

      await tester.enterText(_field('Nouveau mot de passe'), 'ancienmdp');
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'ancienmdp',
      );
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      expect(
        find.text("Le nouveau mot de passe doit être différent de l'actuel."),
        findsOneWidget,
      );
      expect(calls, isEmpty);

      await tester.enterText(_field('Nouveau mot de passe'), 'nouveaumdp1');
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'nouveaumdp1',
      );
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(calls, [('ancienmdp', 'nouveaumdp1')]);
      // Succès visible (bandeau + snackbar) et champs vidés.
      expect(find.text(PasswordService.changedMessage), findsWidgets);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        tester.widget<TextField>(_field('Mot de passe actuel')).controller?.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(_field('Nouveau mot de passe')).controller?.text,
        isEmpty,
      );
      // Pas de « Veuillez saisir… » fantôme après le vidage.
      expect(
        find.text('Veuillez saisir votre mot de passe actuel.'),
        findsNothing,
      );
    });

    testWidgets('ancien mot de passe incorrect : message d\'erreur',
        (tester) async {
      await _pump(
        tester,
        ChangePasswordSection(
          changer: ({required current, required next}) async =>
              const PasswordResult.failure('Ancien mot de passe incorrect.'),
        ),
      );
      await tester.enterText(_field('Mot de passe actuel'), 'mauvais');
      await tester.enterText(_field('Nouveau mot de passe'), 'nouveaumdp1');
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'nouveaumdp1',
      );
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Ancien mot de passe incorrect.'), findsOneWidget);
    });
  });

  group('ChangePasswordSection — retours à l\'écran (V-01, V-04, V-08)', () {
    Future<void> fill(WidgetTester tester, {String current = 'mauvais'}) async {
      await tester.enterText(_field('Mot de passe actuel'), current);
      await tester.enterText(_field('Nouveau mot de passe'), 'nouveaumdp1');
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'nouveaumdp1',
      );
    }

    testWidgets('l\'erreur serveur disparaît dès qu\'on édite un champ',
        (tester) async {
      await _pump(
        tester,
        ChangePasswordSection(
          changer: ({required current, required next}) async =>
              const PasswordResult.failure('Ancien mot de passe incorrect.'),
        ),
      );
      await fill(tester);
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Ancien mot de passe incorrect.'), findsOneWidget);

      await tester.enterText(_field('Mot de passe actuel'), 'corrige');
      await tester.pump();
      expect(find.text('Ancien mot de passe incorrect.'), findsNothing);
    });

    testWidgets('les erreurs de champ sont revalidées à la volée',
        (tester) async {
      await _pump(
        tester,
        ChangePasswordSection(
          changer: ({required current, required next}) async =>
              const PasswordResult.success(PasswordService.changedMessage),
        ),
      );
      await tester.enterText(_field('Mot de passe actuel'), 'ancienmdp');
      await tester.enterText(_field('Nouveau mot de passe'), 'court');
      await tester.enterText(_field('Confirmer le nouveau mot de passe'), 'court');
      await tester.tap(find.text('Modifier le mot de passe'));
      await tester.pump();
      const tooShort =
          'Le mot de passe doit contenir au moins 8 caractères.';
      expect(find.text(tooShort), findsOneWidget);

      // Corrigé : l'erreur périmée part sans nouveau clic sur le bouton.
      await tester.enterText(_field('Nouveau mot de passe'), 'seizecaracteres16');
      await tester.pump();
      expect(find.text(tooShort), findsNothing);
      // La confirmation (« court ») est maintenant en désaccord → signalée ;
      // puis alignée → l'erreur s'efface d'elle-même.
      expect(
        find.text('Les deux mots de passe ne correspondent pas.'),
        findsOneWidget,
      );
      await tester.enterText(
        _field('Confirmer le nouveau mot de passe'),
        'seizecaracteres16',
      );
      await tester.pump();
      expect(
        find.text('Les deux mots de passe ne correspondent pas.'),
        findsNothing,
      );
    });

    testWidgets('les trois champs ont leur œil « Afficher »', (tester) async {
      await _pump(tester, const ChangePasswordSection());
      expect(find.byTooltip('Afficher'), findsNWidgets(3));
      // Chaque œil agit sur SON champ seulement.
      await tester.tap(find.byTooltip('Afficher').last);
      await tester.pump();
      expect(find.byTooltip('Afficher'), findsNWidgets(2));
      expect(find.byTooltip('Masquer'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(_field('Confirmer le nouveau mot de passe'))
            .obscureText,
        isFalse,
      );
      expect(
        tester.widget<TextField>(_field('Nouveau mot de passe')).obscureText,
        isTrue,
      );
    });
  });

  group('PasswordService — limite de 60 s (V-05b)', () {
    setUp(PasswordService.debugResetThrottle);
    tearDown(() {
      PasswordService.clock = DateTime.now;
      PasswordService.debugResetThrottle();
    });

    test('2e demande < 60 s, même adresse : réponse neutre, sans appel',
        () async {
      // Aucun client Supabase n'est initialisé en test : si la limite ne
      // court-circuitait pas, l'appel lèverait / échouerait au lieu de réussir.
      final t0 = DateTime(2026, 11, 16, 10);
      PasswordService.clock = () => t0;
      PasswordService.debugMarkResetSent('Jean@Exemple.fr');
      PasswordService.clock = () => t0.add(const Duration(seconds: 59));
      final r = await PasswordService.sendResetEmail(' jean@exemple.fr ');
      expect(r.ok, isTrue);
      expect(r.message, PasswordService.neutralResetMessage);
      expect(r.message, contains('dans ce navigateur'));
    });

    test('après 60 s la demande repart (donc tente l\'appel réseau)',
        () async {
      final t0 = DateTime(2026, 11, 16, 10);
      PasswordService.clock = () => t0;
      PasswordService.debugMarkResetSent('jean@exemple.fr');
      PasswordService.clock = () => t0.add(const Duration(seconds: 61));
      // Pas de client Supabase en test → l'appel est réellement tenté et
      // échoue en « réseau » : preuve que la limite ne l'a pas court-circuité.
      final r = await PasswordService.sendResetEmail('jean@exemple.fr');
      expect(r.ok, isFalse);
    });

    test('une autre adresse n\'est pas limitée', () async {
      PasswordService.debugMarkResetSent('jean@exemple.fr');
      final r = await PasswordService.sendResetEmail('autre@exemple.fr');
      expect(r.ok, isFalse); // tentée (échec réseau en test), non court-circuitée
    });
  });

  group('Lien de récupération PKCE en échec (V-05a)', () {
    test('code dans l\'URL + AuthException → page « lien expiré »', () {
      final uri = Uri.parse('http://localhost:44785/?recovery=1&code=abc-123');
      expect(
        isFailedRecoveryCodeExchange(
          AuthException('Code verifier could not be found in local storage.'),
          uri,
        ),
        isTrue,
      );
      expect(
        isFailedRecoveryCodeExchange(
          const AuthApiException('invalid flow state', statusCode: '404'),
          uri,
        ),
        isTrue,
      );
    });

    test('sans code, ou erreur réseau, ou autre exception : pas concerné', () {
      final withCode = Uri.parse('http://localhost:44785/?recovery=1&code=abc');
      // Confirmation d'inscription PKCE (`?code=` sans marqueur) : pas concerné.
      final signupCode = Uri.parse('http://localhost:44785/?code=abc');
      expect(
        isFailedRecoveryCodeExchange(const AuthApiException('x'), signupCode),
        isFalse,
      );
      final noCode = Uri.parse('http://localhost:44785/');
      expect(
        isFailedRecoveryCodeExchange(const AuthApiException('x'), noCode),
        isFalse,
      );
      expect(
        isFailedRecoveryCodeExchange(
          AuthRetryableFetchException(message: 'offline'),
          withCode,
        ),
        isFalse,
      );
      expect(isFailedRecoveryCodeExchange(StateError('x'), withCode), isFalse);
    });

    test('le lien de récupération porte le marqueur recovery=1', () {
      expect(
        Uri.parse(PasswordService.recoveryRedirectUrl).queryParameters,
        containsPair('recovery', '1'),
      );
    });

    testWidgets('la page « expiré » explique le navigateur et propose le lien',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ResetPasswordPage(expired: true, hasSession: () => false),
        ),
      );
      expect(find.text('Lien expiré ou déjà utilisé'), findsOneWidget);
      expect(find.textContaining('même navigateur'), findsOneWidget);
      expect(find.textContaining('demandez un nouveau lien'), findsOneWidget);
      expect(find.text('Mot de passe oublié'), findsOneWidget);
    });
  });

  group('page « lien expiré » : sortie vers l\'accueil', () {
    testWidgets('« Retour à l\'accueil » est affiché à côté de « Mot de passe oublié »',
        (tester) async {
      var home = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ResetPasswordPage(
            expired: true,
            hasSession: () => false,
            onGoHome: () => home++,
          ),
        ),
      );
      expect(find.text('Mot de passe oublié'), findsOneWidget);
      expect(find.text('Retour à l\'accueil'), findsOneWidget);
      await tester.tap(find.text('Retour à l\'accueil'));
      expect(home, 1);
    });

    testWidgets('par défaut : navigue vers la route « / »', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/reset-password',
          routes: {
            '/': (_) => const Scaffold(body: Text('ACCUEIL')),
            '/reset-password': (_) =>
                ResetPasswordPage(expired: true, hasSession: () => false),
          },
        ),
      );
      expect(find.text('ACCUEIL'), findsNothing);
      await tester.tap(find.text('Retour à l\'accueil'));
      await tester.pumpAndSettle();
      expect(find.text('ACCUEIL'), findsOneWidget);
    });
  });

  group('/completer-inscription — règle de mot de passe (V-02)', () {
    final profile = UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'invite@exemple.fr',
      fullName: 'Jean Dupont',
    );

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: CompleterInscriptionPage(profileLoader: () async => profile),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('la règle est visible avant la saisie', (tester) async {
      await pumpPage(tester);
      expect(find.text(PasswordRules.hint), findsOneWidget);
    });

    testWidgets('7 caractères refusés (8 exigés), en français', (tester) async {
      await pumpPage(tester);
      final pwd = find.widgetWithText(TextField, 'Mot de passe').first;
      await tester.enterText(pwd, '1234567');
      await tester.tap(find.text('Finaliser mon inscription'));
      await tester.pump();
      expect(
        find.text('Le mot de passe doit contenir au moins 8 caractères.'),
        findsOneWidget,
      );
    });
  });
}
