import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/reset_password_page.dart';
import 'package:habitafrance/presentation/users/locataires/completer_inscription_page.dart';
import 'package:habitafrance/presentation/widgets/inviter_locataire_dialog.dart'
    show invitationDateEntree, invitationFeedback, prepareLocataireName;
import 'package:material_ui/material_ui.dart';

void main() {
  group('prepareLocataireName (préremplissage du nom)', () {
    test('un e-mail tapé dans la recherche ne devient jamais le nom', () {
      expect(prepareLocataireName('jean@exemple.fr'), '');
      expect(prepareLocataireName('jean.dupont@'), '');
      expect(prepareLocataireName('@exemple'), '');
    });

    test('vide, null, sans lettre → rien', () {
      expect(prepareLocataireName(null), '');
      expect(prepareLocataireName('   '), '');
      expect(prepareLocataireName('0612345678'), '');
    });

    test('capitalise chaque mot, y compris après - et \'', () {
      expect(prepareLocataireName('jean dupont'), 'Jean Dupont');
      expect(prepareLocataireName('  sofia   bernard '), 'Sofia Bernard');
      expect(prepareLocataireName('jean-pierre martin'), 'Jean-Pierre Martin');
      expect(prepareLocataireName("marie d'angelo"), "Marie D'Angelo");
      expect(prepareLocataireName('élodie renard'), 'Élodie Renard');
    });

    test('ne touche pas au reste des mots déjà saisis', () {
      expect(prepareLocataireName('Jean McDonald'), 'Jean McDonald');
      expect(prepareLocataireName('DUPONT'), 'DUPONT');
    });
  });

  group('invitationFeedback (message selon emailSent)', () {
    test('e-mail parti → succès nommant l\'adresse', () {
      final f = invitationFeedback(email: 'a@b.fr', emailSent: true);
      expect(f.message, 'Invitation envoyée à a@b.fr.');
      expect(f.isWarning, isFalse);
    });

    test('e-mail non parti → avertissement + marche à suivre', () {
      final f = invitationFeedback(email: 'a@b.fr', emailSent: false);
      expect(f.isWarning, isTrue);
      expect(
        f.message,
        contains('Compte créé mais l\'e-mail n\'a pas pu être'),
      );
      expect(f.message, contains('« Renvoyer »'));
      expect(f.message, contains('Locataires invités'));
      expect(f.message, isNot(contains('Invitation envoyée')));
    });
  });

  group('invitationDateEntree', () {
    final edl = DateTime(2026, 11, 20);
    test('entrée : début du bail s\'il est connu, sinon date de l\'EDL', () {
      expect(
        invitationDateEntree(
          typeEdl: 'entree',
          edlDate: edl,
          dateDebutBail: DateTime(2026, 12, 1),
        ),
        DateTime(2026, 12, 1),
      );
      expect(invitationDateEntree(typeEdl: 'entree', edlDate: edl), edl);
    });
    test('sortie : aucune date d\'entrée annoncée', () {
      expect(invitationDateEntree(typeEdl: 'sortie', edlDate: edl), isNull);
    });
  });

  group('invitationCreatorSentence (/completer-inscription)', () {
    test('nom du créateur', () {
      expect(
        invitationCreatorSentence(name: 'Camille Dubois', role: 'proprietaire'),
        'Camille Dubois a créé un profil pour vous.',
      );
      expect(
        invitationCreatorSentence(name: 'Camille Dubois'),
        'Camille Dubois a créé un profil pour vous.',
      );
    });
    test('super admin → « Un administrateur », sans son nom', () {
      expect(
        invitationCreatorSentence(name: 'Root', role: 'super_admin'),
        'Un administrateur a créé un profil pour vous.',
      );
    });
    test('compte ancien sans métadonnée → formulation neutre (pas « propriétaire »)', () {
      final s = invitationCreatorSentence();
      expect(s, 'Un profil a été créé pour vous.');
      expect(s, isNot(contains('propriétaire')));
      expect(invitationCreatorSentence(name: '  '), s);
    });
  });

  group('expiredLinkText', () {
    test('invitation : parle d\'invitation, pas de réinitialisation', () {
      final t = expiredLinkText(invitation: true);
      expect(t, contains('Votre invitation a expiré'));
      expect(t, contains('la personne qui vous a invité'));
      expect(t, isNot(contains('réinitialisation')));
    });
    test('réinitialisation : parle de réinitialisation', () {
      expect(
        expiredLinkText(invitation: false),
        contains('Ce lien de réinitialisation'),
      );
    });
    test(
      'inconnu : neutre, ni « réinitialisation » ni « invitation a expiré »',
      () {
        final t = expiredLinkText();
        expect(t, startsWith('Ce lien a expiré ou a déjà été utilisé'));
        expect(t, isNot(contains('réinitialisation')));
        expect(t, contains('même navigateur'));
        expect(t, contains('demandez un nouveau lien'));
      },
    );
    test('réinitialisation et inconnu : conseillent d\'ouvrir vite, sans chiffre', () {
      for (final t in [expiredLinkText(invitation: false), expiredLinkText()]) {
        expect(t, contains('rapidement'));
        expect(t, contains('même navigateur'));
        // Aucune durée promise : la fenêtre PKCE dépend de l'environnement.
        expect(RegExp(r'\d').hasMatch(t), isFalse);
        expect(t, isNot(contains('un certain temps')));
      }
    });
    test('modèle d\'e-mail recovery : même consigne, sans durée chiffrée', () {
      final html = File('../backend/supabase/templates/recovery.html').readAsStringSync();
      expect(html, contains('rapidement'));
      expect(html, contains('même navigateur'));
      expect(html, isNot(contains("un certain temps")));
    });
    test('réinitialisation et inconnu : conseillent même navigateur + adresse', () {
      const conseil =
          'Redemandez un lien depuis le même navigateur et la même adresse.';
      expect(expiredLinkText(invitation: false), contains(conseil));
      expect(expiredLinkText(), contains(conseil));
      expect(expiredLinkText(invitation: true), isNot(contains(conseil)));
    });
  });

  Future<void> pump(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: w));
    await tester.pump();
    await tester.pump();
  }

  group('ResetPasswordPage — écran « expiré »', () {
    testWidgets('invitation expirée', (tester) async {
      await pump(
        tester,
        ResetPasswordPage(
          expired: true,
          invitation: true,
          hasSession: () => false,
        ),
      );
      expect(find.text('Lien expiré ou déjà utilisé'), findsOneWidget);
      expect(find.textContaining('Votre invitation a expiré'), findsOneWidget);
      expect(find.textContaining('réinitialisation'), findsNothing);
    });

    testWidgets('type inconnu : texte neutre', (tester) async {
      await pump(
        tester,
        ResetPasswordPage(expired: true, hasSession: () => false),
      );
      expect(
        find.textContaining('Ce lien a expiré ou a déjà été utilisé'),
        findsOneWidget,
      );
    });
  });

  group('CompleterInscriptionPage — qui a créé le profil', () {
    final profile = UsersClient(
      id: 'u1',
      createdAt: DateTime(2026, 1, 1),
      email: 'invite@exemple.fr',
      fullName: 'Jean Dupont',
    );

    testWidgets('nomme le créateur', (tester) async {
      await pump(
        tester,
        CompleterInscriptionPage(
          profileLoader: () async => profile,
          inviterReader: () => (name: 'Camille Dubois', role: 'proprietaire'),
        ),
      );
      expect(
        find.textContaining('Camille Dubois a créé un profil pour vous.'),
        findsOneWidget,
      );
      expect(find.textContaining('Votre propriétaire'), findsNothing);
    });

    testWidgets('créé par le super admin → « Un administrateur »', (
      tester,
    ) async {
      await pump(
        tester,
        CompleterInscriptionPage(
          profileLoader: () async => profile,
          inviterReader: () => (name: 'Root', role: 'super_admin'),
        ),
      );
      expect(
        find.textContaining('Un administrateur a créé un profil pour vous.'),
        findsOneWidget,
      );
    });

    testWidgets('lien invalide : « Votre invitation a expiré »', (
      tester,
    ) async {
      await pump(
        tester,
        CompleterInscriptionPage(profileLoader: () async => null),
      );
      expect(find.textContaining('Votre invitation a expiré'), findsOneWidget);
      expect(find.textContaining('votre propriétaire'), findsNothing);
    });
  });
}
