import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/my_app.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SignedOutAction _action({
  SignOutReason? reason,
  bool fromBroadcast = false,
  bool timedOut = false,
  bool hadSession = true,
  String? top = '/profile',
  bool canPop = true,
}) => actionForSignedOut(
  reason: reason,
  fromBroadcast: fromBroadcast,
  timedOut: timedOut,
  hadSession: hadSession,
  topRouteName: top,
  canPop: canPop,
);

void main() {
  group('actionForSignedOut', () {
    test('jeton expiré → message « session expirée »', () {
      expect(
        _action(reason: SignOutReason.sessionExpired),
        SignedOutAction.expiredNotice,
      );
      // Même détecté au démarrage (aucune session vue dans cet onglet).
      expect(
        _action(
          reason: SignOutReason.sessionExpired,
          hadSession: false,
          top: '/',
          canPop: false,
        ),
        SignedOutAction.expiredNotice,
      );
    });

    test('inactivité (SessionGuard) → message', () {
      expect(
        _action(reason: SignOutReason.userInitiated, timedOut: true),
        SignedOutAction.expiredNotice,
      );
    });

    test('session absente : message seulement si une session existait', () {
      expect(
        _action(reason: SignOutReason.sessionMissing),
        SignedOutAction.expiredNotice,
      );
      expect(
        _action(
          reason: SignOutReason.sessionMissing,
          hadSession: false,
          top: '/',
          canPop: false,
        ),
        SignedOutAction.none,
      );
    });

    test('déconnexion volontaire → jamais de message, pile vidée', () {
      expect(
        _action(reason: SignOutReason.userInitiated),
        SignedOutAction.clearStack,
      );
      // Accueil empilé sur lui-même (flèche « ← » orpheline).
      expect(
        _action(reason: SignOutReason.userInitiated, top: '/'),
        SignedOutAction.clearStack,
      );
      // Déjà sur l'accueil seul : rien à faire.
      expect(
        _action(reason: SignOutReason.userInitiated, top: '/', canPop: false),
        SignedOutAction.none,
      );
    });

    test('déconnexion faite dans un autre onglet → pas de message', () {
      expect(
        _action(reason: null, fromBroadcast: true),
        SignedOutAction.clearStack,
      );
      expect(
        _action(
          reason: SignOutReason.sessionExpired,
          fromBroadcast: true,
          timedOut: true,
        ),
        SignedOutAction.clearStack,
      );
    });

    test('pages qui gèrent leur propre sortie → laissées en place', () {
      for (final route in [
        '/reset-password',
        '/confirmation-locataire',
        '/completer-inscription',
      ]) {
        expect(
          _action(reason: SignOutReason.userInitiated, top: route),
          SignedOutAction.none,
        );
      }
    });
  });
}
