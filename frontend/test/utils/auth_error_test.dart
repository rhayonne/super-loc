import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/retry_after_tracker.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('authErrorMessage — doublon de téléphone', () {
    test('préfère le message du trigger, déjà rédigé en français', () {
      // Le trigger `users_client_phone_unique_locataire` lève ce texte : il est
      // plus précis que ce qu'on réécrirait (il dit « locataire »).
      final e = PostgrestException(
        message:
            'Ce numéro de téléphone est déjà utilisé par un autre compte locataire.',
        code: '23505',
      );

      expect(authErrorMessage(e),
          'Ce numéro de téléphone est déjà utilisé par un autre compte locataire.');
    });

    test('reconnaît la contrainte même sans message lisible', () {
      final e = PostgrestException(
        message: 'duplicate key value violates unique constraint '
            '"users_client_phone_unique_locataire"',
        code: '23505',
      );

      expect(authErrorMessage(e), contains('déjà utilisé'));
      expect(authErrorMessage(e), contains('locataire'));
      expect(authErrorMessage(e), isNot(contains('duplicate key')));
    });

    test('doublon d’e-mail reste distingué du téléphone', () {
      final e = PostgrestException(
        message: 'duplicate key value violates unique constraint '
            '"users_client_email_unique_ci"',
        code: '23505',
      );

      expect(authErrorMessage(e), 'Un compte existe déjà avec cet e-mail.');
    });

    test('doublon non identifié → message générique, jamais le SQL brut', () {
      final e = PostgrestException(
        message: 'duplicate key value violates unique constraint "autre_chose"',
        code: '23505',
      );

      expect(authErrorMessage(e), isNot(contains('duplicate key')));
      expect(authErrorMessage(e), contains('déjà utilisées'));
    });
  });

  group('authErrorMessage — inscription publique', () {
    test('plus de branche « téléphone » : le signup du nouveau backend est '
        'neutre et ne renvoie jamais « Database error saving new user »', () {
      // Cette branche orientait vers le téléphone ; elle est morte depuis E4d
      // (téléphone en conflit = perfil sans téléphone, jamais d'erreur).
      final msg = authErrorMessage(AuthException('Database error saving new user'));
      expect(msg, isNot(contains('téléphone')));
      expect(msg, isNot(contains('Mon Profil')));
    });

    test('n’avale pas les erreurs d’authentification classiques', () {
      expect(
        authErrorMessage(AuthException('Invalid login credentials')),
        'E-mail ou mot de passe incorrect.',
      );
    });

    test('les erreurs réseau restent des erreurs réseau', () {
      expect(
        authErrorMessage(Exception('Failed to fetch')),
        contains('Connexion impossible'),
      );
    });
  });

  group('authErrorMessage — nouveau backend (E4c/E4d)', () {
    test('login_verification_required : confirmer par e-mail pour continuer',
        () {
      final msg = authErrorMessage(
        const AuthApiException(
          'x',
          statusCode: '403',
          code: 'login_verification_required',
        ),
      );
      expect(msg, contains('e-mail'));
      expect(msg, contains('confirm'));
      expect(msg, isNot(contains('incorrect')));
    });

    test('email_not_confirmed → consulter la boîte mail', () {
      expect(
        authErrorMessage(
          const AuthApiException('x', statusCode: '400', code: 'email_not_confirmed'),
        ),
        contains('boîte mail'),
      );
    });

    test('otp_expired → lien expiré ou déjà utilisé', () {
      final msg = authErrorMessage(
        const AuthApiException('x', statusCode: '400', code: 'otp_expired'),
      );
      expect(msg, contains('expiré'));
      expect(msg, contains('déjà été utilisé'));
    });

    test('429 du POST direct : « réessayez dans N s » (Retry-After)', () {
      final msg = authErrorMessage(
        const PgAuthException(
          'x',
          statusCode: '429',
          code: 'over_request_rate_limit',
          retryAfterSeconds: 12,
        ),
      );
      expect(msg, 'Trop de tentatives, réessayez dans 12 s.');
    });

    test('429 de gotrue (en-tête perdu) : lit le Retry-After enregistré', () {
      RetryAfterTracker.record(7);
      final msg = authErrorMessage(
        const AuthApiException(
          'x',
          statusCode: '429',
          code: 'over_request_rate_limit',
        ),
      );
      expect(msg, 'Trop de tentatives, réessayez dans 7 s.');
      // consommé : la 2e erreur ne réutilise pas une valeur périmée
      expect(
        authErrorMessage(
          const AuthApiException('x', statusCode: '429', code: 'over_request_rate_limit'),
        ),
        'Trop de tentatives. Réessayez dans quelques minutes.',
      );
    });

    test('429 sans Retry-After connu : message générique', () {
      RetryAfterTracker.clear();
      expect(
        authErrorMessage(
          const AuthApiException('x', statusCode: '429', code: 'over_email_send_rate_limit'),
        ),
        'Trop de tentatives. Réessayez dans quelques minutes.',
      );
    });

    test('weak_password du POST direct', () {
      expect(
        authErrorMessage(
          const PgAuthException('x', statusCode: '422', code: 'weak_password'),
        ),
        contains('trop faible'),
      );
    });
  });

  group('RetryAfterTracker / RetryAfterClient', () {
    test('un Retry-After périmé (> 10 s) n\'est pas repris', () {
      var t = DateTime(2026, 11, 30, 12);
      RetryAfterTracker.clock = () => t;
      addTearDown(() => RetryAfterTracker.clock = DateTime.now);
      RetryAfterTracker.record(30);
      t = t.add(const Duration(seconds: 11));
      expect(RetryAfterTracker.take(), isNull);
    });

    test('le client enregistre le Retry-After d\'un 429 et laisse passer', () async {
      RetryAfterTracker.clear();
      final inner = MockClient(
        (_) async => http.Response('{}', 429, headers: {'retry-after': '9'}),
      );
      final c = RetryAfterClient(inner);
      final r = await c.get(Uri.parse('http://x.test/a'));
      expect(r.statusCode, 429);
      expect(RetryAfterTracker.take(), 9);
    });

    test('réponse 200 : rien d\'enregistré', () async {
      RetryAfterTracker.clear();
      final c = RetryAfterClient(
        MockClient((_) async => http.Response('{}', 200, headers: {'retry-after': '9'})),
      );
      await c.get(Uri.parse('http://x.test/a'));
      expect(RetryAfterTracker.take(), isNull);
    });
  });
}
