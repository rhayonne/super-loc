import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:habitafrance/presentation/my_app.dart';

void main() {
  group('routeForRecoverySession', () {
    test('invité non activé (needs_completion) → fin d\'inscription', () {
      expect(
        routeForRecoverySession(needsCompletion: true),
        RecoveryRoute.completerInscription,
      );
    });

    test('compte déjà activé (« Mot de passe oublié ») → nouveau mot de passe',
        () {
      expect(
        routeForRecoverySession(needsCompletion: false),
        RecoveryRoute.resetPassword,
      );
    });
  });

  group('routeForRedeemedLink — lien ?ott=&k= du nouveau backend', () {
    RedeemRoute route(
      AuthLinkKind? kind, {
      bool needs = false,
      bool setup = false,
    }) => routeForRedeemedLink(
      kind: kind,
      needsCompletion: needs,
      passwordSetupRequired: setup,
    );

    test('confirmation (session limitée) → choisir le mot de passe', () {
      expect(
        route(AuthLinkKind.confirmation, setup: true),
        RedeemRoute.choosePassword,
      );
    });

    test('password_setup_required prime sur le type annoncé', () {
      expect(route(null, setup: true), RedeemRoute.choosePassword);
      expect(route(AuthLinkKind.recovery, setup: true), RedeemRoute.choosePassword);
    });

    test('invitation → fin d\'inscription', () {
      expect(route(AuthLinkKind.invite, needs: true), RedeemRoute.completerInscription);
    });

    test('récupération d\'un compte actif → nouveau mot de passe', () {
      expect(route(AuthLinkKind.recovery), RedeemRoute.resetPassword);
    });

    test('récupération d\'un invité pas encore activé → fin d\'inscription '
        '(même règle que routeForRecoverySession)', () {
      expect(
        route(AuthLinkKind.recovery, needs: true),
        RedeemRoute.completerInscription,
      );
      expect(
        routeForRecoverySession(needsCompletion: true),
        RecoveryRoute.completerInscription,
      );
    });

    test('déblocage de connexion → profil (session normale)', () {
      expect(route(AuthLinkKind.loginUnlock), RedeemRoute.profile);
    });

    test('type inconnu et rien à compléter → profil', () {
      expect(route(null), RedeemRoute.profile);
    });
  });

  group('navigationForRedeemOutcome — où va l\'écran après l\'échange', () {
    RedeemOutcome ok(AuthLinkKind kind, {bool needs = false}) => RedeemOutcome.test(
      RedeemStatus.signedIn,
      kind: kind,
      needsCompletion: needs,
    );

    test('confirmation → /choisir-mot-de-passe', () {
      final n = navigationForRedeemOutcome(
        RedeemOutcome.test(RedeemStatus.setupRequired, kind: AuthLinkKind.confirmation),
      );
      expect(n!.route, '/choisir-mot-de-passe');
      expect(n.arguments, isNull);
    });

    test('récupération → /reset-password ; invitation → /completer-inscription',
        () {
      expect(navigationForRedeemOutcome(ok(AuthLinkKind.recovery))!.route,
          '/reset-password');
      expect(navigationForRedeemOutcome(ok(AuthLinkKind.invite, needs: true))!.route,
          '/completer-inscription');
    });

    test('déblocage → /profile avec un mot pour changer le mot de passe', () {
      final n = navigationForRedeemOutcome(ok(AuthLinkKind.loginUnlock))!;
      expect(n.route, '/profile');
      expect(n.notice, contains('Mon Profil'));
    });

    test('lien expiré : page « lien expiré » adaptée au type', () {
      RedeemNavigation exp(AuthLinkKind? k) => navigationForRedeemOutcome(
        RedeemOutcome.expired(kind: k),
      )!;
      expect(exp(AuthLinkKind.recovery).route, '/reset-password');
      expect(exp(AuthLinkKind.recovery).arguments, 'expired');
      expect(exp(AuthLinkKind.invite).arguments, 'expired-invitation');
      expect(exp(AuthLinkKind.confirmation).route, '/choisir-mot-de-passe');
      expect(exp(AuthLinkKind.confirmation).arguments, 'expired');
      expect(exp(null).arguments, 'expired');
    });

    test('échec réseau : pas de navigation (message à part)', () {
      expect(
        navigationForRedeemOutcome(const RedeemOutcome.failed('x')),
        isNull,
      );
    });
  });
}
