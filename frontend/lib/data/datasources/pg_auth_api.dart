import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:habitafrance/config/env_config.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Erreur 4xx de l'auth du **nouveau backend** (cible `pg`). Même famille que
/// les erreurs de `gotrue` ([AuthApiException]) : `authErrorMessage` les traite
/// donc par le même chemin, qu'elles viennent de `signInWithPassword` ou d'un
/// POST direct d'ici. Ajoute le `Retry-After` d'un 429, que `gotrue-dart`
/// jette (il ne garde pas les en-têtes de réponse).
class PgAuthException extends AuthApiException {
  /// Secondes avant de pouvoir réessayer (en-tête `Retry-After`), si présent.
  final int? retryAfterSeconds;

  const PgAuthException(
    super.message, {
    super.statusCode,
    super.code,
    this.retryAfterSeconds,
  });

  @override
  String toString() =>
      'PgAuthException(status: $statusCode, code: $code, retryAfter: $retryAfterSeconds)';
}

/// Session renvoyée par `/password/set` (même forme que `/token`).
class PgSessionTokens {
  final String accessToken;
  final String refreshToken;
  const PgSessionTokens({
    required this.accessToken,
    required this.refreshToken,
  });
}

/// Résultat de `POST /auth/v1/redeem` : une session + ce que le lien était.
class PgRedeemResult extends PgSessionTokens {
  /// `confirmation` | `recovery` | `invite` | `login_unlock`.
  final String? kind;

  /// Compte invité qui n'a pas encore choisi son mot de passe.
  final bool needsCompletion;

  /// `true` (kind=`confirmation`) : la session est **LIMITÉE** (30 min) — elle
  /// ne sert qu'à `POST /password/set`. PostgREST et `/functions/v1` la refusent.
  final bool passwordSetupRequired;

  const PgRedeemResult({
    required super.accessToken,
    required super.refreshToken,
    required this.kind,
    required this.needsCompletion,
    required this.passwordSetupRequired,
  });
}

/// Client HTTP **direct** des endpoints d'auth que `gotrue-dart` ne sait pas
/// appeler (E4c/E4d, `docs/infra/BACKEND_SPRING.md` § 10) :
///
/// - `POST /auth/v1/signup` — **sans mot de passe** (le `signUp` de gotrue-dart
///   l'exige ; le backend le jette de toute façon) ;
/// - `POST /auth/v1/redeem` — échange le jeton à usage unique du lien e-mail ;
/// - `POST /auth/v1/password/set` — 1er mot de passe (session limitée) ;
/// - `POST /auth/v1/password/change` — changement (ancien mot de passe, ou
///   session fraîche issue d'un lien).
///
/// Les jetons et mots de passe ne sont **jamais** journalisés ni repris dans un
/// message d'erreur. Aucune dépendance à `Supabase.instance` : testable avec un
/// `MockClient`.
class PgAuthApi {
  final String baseUrl;
  final String anonKey;
  final http.Client? _client;
  final Duration timeout;

  PgAuthApi({
    required String baseUrl,
    required this.anonKey,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
       // ignore: prefer_initializing_formals — un paramètre nommé ne peut pas être privé
       _client = client;

  /// Instance câblée sur la cible courante (`SUPA_URL_PG` / `SUP_ANNON_KEY_PG`).
  /// Surchargeable en test via [debugOverride].
  static PgAuthApi get fromEnv =>
      _override ??
      PgAuthApi(
        baseUrl: EnvConfig.supabaseUrl,
        anonKey: EnvConfig.supabaseAnonKey,
      );

  static PgAuthApi? _override;

  @visibleForTesting
  static set debugOverride(PgAuthApi? api) => _override = api;

  /// Métadonnées de l'inscription : **liste blanche** (celle du backend,
  /// `signup_meta`) — jamais un champ de plus. `type_code` ne peut être que
  /// `locataire` ou `proprietaire` côté serveur, qui ignore tout le reste.
  static Map<String, dynamic> signupData({
    required String fullName,
    required String typeCode,
    String? phone,
    int? age,
    DateTime? dateOfBirth,
  }) {
    final d = <String, dynamic>{'full_name': fullName, 'type_code': typeCode};
    if (phone != null && phone.isNotEmpty) d['phone'] = phone;
    if (age != null) d['age'] = age;
    if (dateOfBirth != null) {
      d['date_of_birth'] = dateOfBirth.toIso8601String().substring(0, 10);
    }
    return d;
  }

  /// `POST /auth/v1/signup`. Réponse **neutre** (200 identique que l'e-mail
  /// existe ou non) : on ne lit donc **pas** le corps — il n'y a rien de vrai
  /// à en tirer, et ne pas le lire garantit qu'aucun écran ne s'en serve.
  Future<void> signUp({
    required String email,
    required Map<String, dynamic> data,
    String? redirectTo,
  }) async {
    await _post(
      '/auth/v1/signup',
      {'email': email, 'data': data},
      query: {
        if (redirectTo != null && redirectTo.isNotEmpty)
          'redirect_to': redirectTo,
      },
    );
  }

  /// `POST /auth/v1/redeem`. Une seule tentative possible par jeton : un 2e POST
  /// du même jeton répond `otp_expired` — l'appelant ne doit donc jamais le
  /// rejouer (voir `AuthService.redeemLink`).
  Future<PgRedeemResult> redeem({required String token, String? kind}) async {
    final body = await _post('/auth/v1/redeem', {
      'token': token,
      if (kind != null && kind.isNotEmpty) 'kind': kind,
    });
    final t = _tokens(body);
    return PgRedeemResult(
      accessToken: t.accessToken,
      refreshToken: t.refreshToken,
      kind: body['kind'] as String?,
      needsCompletion: body['needs_completion'] == true,
      passwordSetupRequired: body['password_setup_required'] == true,
    );
  }

  /// `POST /auth/v1/password/set` avec le jeton de la session **limitée**.
  /// Renvoie la session NORMALE (la limitée et les liens en attente meurent).
  Future<PgSessionTokens> passwordSet({
    required String password,
    required String accessToken,
  }) async {
    final body = await _post(
      '/auth/v1/password/set',
      {'password': password},
      bearer: accessToken,
    );
    return _tokens(body);
  }

  /// `POST /auth/v1/password/change`. [currentPassword] absent = session issue
  /// d'un lien (invitation/récupération, valable 15 min sans ancien mot de
  /// passe). La réponse (l'objet `user`) est ignorée.
  Future<void> passwordChange({
    required String newPassword,
    String? currentPassword,
    required String accessToken,
  }) async {
    await _post(
      '/auth/v1/password/change',
      {
        'new_password': newPassword,
        'current_password': ?currentPassword,
      },
      bearer: accessToken,
    );
  }

  PgSessionTokens _tokens(Map<String, dynamic> body) {
    final at = body['access_token'];
    final rt = body['refresh_token'];
    if (at is! String || rt is! String || at.isEmpty || rt.isEmpty) {
      // 200 sans session : le serveur ne suit pas le contrat. Réessayable.
      throw AuthRetryableFetchException(message: 'réponse inattendue');
    }
    return PgSessionTokens(accessToken: at, refreshToken: rt);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    String? bearer,
    Map<String, String> query = const {},
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: query.isEmpty ? null : query,
    );
    final c = _client ?? http.Client();
    http.Response res;
    try {
      res = await c
          .post(
            uri,
            headers: {
              'apikey': anonKey,
              // Comme supabase_flutter : sans session, la clé publique sert de
              // Bearer (le backend l'accepte, il ne valide pas `apikey`).
              'Authorization': 'Bearer ${bearer ?? anonKey}',
              'Content-Type': 'application/json',
              'X-Supabase-Api-Version': '2024-01-01',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw AuthRetryableFetchException(message: 'délai dépassé');
    } catch (_) {
      // Hors-ligne, CORS, DNS… avant toute réponse. Pas de détail (peut
      // contenir l'URL, donc éventuellement le jeton d'un lien).
      throw AuthRetryableFetchException(message: 'réseau indisponible');
    } finally {
      if (_client == null) c.close();
    }

    if (res.statusCode >= 500) {
      throw AuthRetryableFetchException(
        message: 'service indisponible',
        statusCode: res.statusCode.toString(),
      );
    }
    Map<String, dynamic> data = const {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map<String, dynamic>) data = d;
    } catch (_) {
      // corps vide / non JSON : on ne garde que le statut.
    }
    if (res.statusCode >= 400) {
      throw PgAuthException(
        _message(data),
        statusCode: res.statusCode.toString(),
        code: (data['code'] ?? data['error_code']) is String
            ? (data['code'] ?? data['error_code']) as String
            : null,
        retryAfterSeconds: int.tryParse(res.headers['retry-after'] ?? ''),
      );
    }
    return data;
  }

  static String _message(Map<String, dynamic> d) {
    for (final k in ['msg', 'message', 'detail', 'error']) {
      final v = d[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return 'Erreur';
  }
}
