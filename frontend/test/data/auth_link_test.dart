import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/auth_link.dart';

void main() {
  group('AuthLink.fromUri — lien reçu par e-mail (?ott=…&k=…)', () {
    test('lit le jeton et le type', () {
      final l = AuthLink.fromUri(
        Uri.parse('http://localhost:44785/?ott=abc_DEF-123&k=confirmation'),
      );
      expect(l, isNotNull);
      expect(l!.token, 'abc_DEF-123');
      expect(l.kind, AuthLinkKind.confirmation);
    });

    test('garde le marqueur recovery=1 sans gêner la lecture', () {
      final l = AuthLink.fromUri(
        Uri.parse('http://localhost:44785/?recovery=1&ott=zz&k=recovery'),
      );
      expect(l!.kind, AuthLinkKind.recovery);
    });

    test('invite ET invitation désignent le lien d\'invitation', () {
      for (final k in ['invite', 'invitation']) {
        expect(
          AuthLink.fromUri(Uri.parse('http://x/?ott=t&k=$k'))!.kind,
          AuthLinkKind.invite,
          reason: k,
        );
      }
    });

    test('login_unlock', () {
      expect(
        AuthLink.fromUri(Uri.parse('http://x/?ott=t&k=login_unlock'))!.kind,
        AuthLinkKind.loginUnlock,
      );
    });

    test('type inconnu : le lien est gardé (le serveur tranchera), kind nul', () {
      final l = AuthLink.fromUri(Uri.parse('http://x/?ott=t&k=autre'));
      expect(l, isNotNull);
      expect(l!.kind, isNull);
      expect(l.rawKind, 'autre');
    });

    test('sans type : jeton seul (le serveur déduit du jeton)', () {
      final l = AuthLink.fromUri(Uri.parse('http://x/?ott=t'));
      expect(l!.rawKind, isNull);
    });

    test('sans ott (ou vide) → pas un lien d\'auth', () {
      expect(AuthLink.fromUri(Uri.parse('http://x/')), isNull);
      expect(AuthLink.fromUri(Uri.parse('http://x/?k=recovery')), isNull);
      expect(AuthLink.fromUri(Uri.parse('http://x/?ott=&k=recovery')), isNull);
    });

    test('jeton aux caractères inattendus → ignoré (jamais injecté)', () {
      expect(AuthLink.fromUri(Uri.parse('http://x/?ott=a%20b&k=recovery')), isNull);
      expect(AuthLink.fromUri(Uri.parse('http://x/?ott=%3Cscript%3E')), isNull);
    });
  });

  group('AuthLink.cleaned — l\'ott ne reste pas dans l\'URL / l\'historique', () {
    test('retire ott et k, garde le reste', () {
      final u = AuthLink.cleaned(
        Uri.parse('http://localhost:44785/?recovery=1&ott=secret&k=recovery&tour=x'),
      );
      expect(u.toString(), isNot(contains('secret')));
      expect(u.toString(), isNot(contains('ott')));
      expect(u.queryParameters, {'recovery': '1', 'tour': 'x'});
      expect(u.path, '/');
    });

    test('sans autre paramètre : plus de « ? »', () {
      final u = AuthLink.cleaned(Uri.parse('http://localhost:44785/?ott=s&k=recovery'));
      expect(u.hasQuery, isFalse);
    });
  });

  group('AuthLink.once — un jeton ne part qu\'une fois', () {
    test('le 2e POST du même jeton répondrait otp_expired : on l\'évite', () {
      AuthLink.debugReset();
      expect(AuthLink.once('t1'), isTrue);
      expect(AuthLink.once('t1'), isFalse);
      expect(AuthLink.once('t2'), isTrue);
    });
  });
}
