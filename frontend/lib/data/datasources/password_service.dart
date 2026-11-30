import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Règles de mot de passe **partagées** par tous les écrans qui en demandent un
/// (récupération, changement depuis « Mon Profil »). Une seule source : la
/// règle affichée AVANT la saisie ([hint]) et celle qui est vérifiée
/// ([validateNew]) ne peuvent pas diverger.
class PasswordRules {
  PasswordRules._();

  static const int minLength = 8;

  /// Règle affichée sous/à côté du champ, avant que la personne ne tape.
  static const String hint = 'Au moins 8 caractères.';

  static String? validateNew(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Veuillez saisir un mot de passe.';
    if (v.length < minLength) {
      return 'Le mot de passe doit contenir au moins $minLength caractères.';
    }
    return null;
  }

  static String? validateConfirmation(String? value, String? original) {
    if ((value ?? '').isEmpty) return 'Veuillez confirmer le mot de passe.';
    if (value != original) {
      return 'Les deux mots de passe ne correspondent pas.';
    }
    return null;
  }
}

/// Issue d'une opération sur le mot de passe.
class PasswordResult {
  final bool ok;

  /// Message prêt à afficher (français). Pour un succès : le message de
  /// confirmation ; pour un échec : la cause, sans jargon.
  final String message;

  /// `true` quand l'échec vient d'une session absente/expirée (lien de
  /// récupération périmé ou déjà utilisé) : l'écran propose alors de
  /// redemander un lien au lieu d'afficher une simple erreur.
  final bool sessionExpired;

  const PasswordResult.success(this.message)
    : ok = true,
      sessionExpired = false;

  const PasswordResult.failure(this.message, {this.sessionExpired = false})
    : ok = false;
}

/// Résultat de la vérification du mot de passe actuel.
enum PasswordVerification { ok, wrong, rateLimited, network, error }

/// Récupération et changement de mot de passe (Supabase Auth).
///
/// Méthodes `static` comme les autres datasources ; **ne lèvent jamais** : tout
/// échec revient sous forme de [PasswordResult] avec un message français.
class PasswordService {
  PasswordService._();

  /// Message affiché après une demande de lien — **identique** que le compte
  /// existe ou non, pour ne pas révéler l'existence d'un compte.
  ///
  /// La fin (« dans ce navigateur ») n'est pas un détail : le lien de
  /// récupération est lié au navigateur qui a fait la demande (flux PKCE, voir
  /// [sendResetEmail]) et ne fonctionne pas ailleurs.
  static const String neutralResetMessage =
      "Si un compte existe pour cette adresse, un e-mail vient d'être envoyé. "
      'Ouvrez le lien reçu dans ce navigateur.';

  /// Message de succès d'un changement de mot de passe.
  static const String changedMessage = 'Mot de passe modifié.';

  /// Délai minimal entre deux demandes de lien pour la **même** adresse.
  static const Duration resetCooldown = Duration(seconds: 60);

  /// Dernière demande réussie par adresse (minuscules). En mémoire seulement :
  /// il s'agit d'éviter le double-clic / la re-demande immédiate, pas de poser
  /// une limite de sécurité (celle-ci est côté GoTrue).
  static final Map<String, DateTime> _lastResetSent = {};

  /// Fabrique du client HTTP de [verifyCurrentPassword] — remplaçable en test
  /// (`MockClient`).
  @visibleForTesting
  static http.Client Function() httpClientFactory = http.Client.new;

  /// Horloge — remplaçable en test.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Simule une demande déjà envoyée pour [email] à l'instant courant (tests).
  @visibleForTesting
  static void debugMarkResetSent(String email) =>
      _lastResetSent[email.trim().toLowerCase()] = clock();

  @visibleForTesting
  static void debugResetThrottle() => _lastResetSent.clear();

  static bool _resetThrottled(String email) {
    final last = _lastResetSent[email.trim().toLowerCase()];
    return last != null && clock().difference(last) < resetCooldown;
  }

  static const String _networkMessage =
      'Connexion impossible. Vérifiez votre connexion internet et réessayez.';
  static const String _rateLimitMessage =
      'Trop de demandes. Patientez quelques minutes avant de réessayer.';

  /// Base d'URL vers laquelle le lien de récupération redirige : la **racine**
  /// de l'app (même base que le lien d'invitation — le serveur de dev ne sert
  /// que `/`). Le jeton est géré par supabase_flutter ; l'e-mail de la
  /// personne n'apparaît jamais dans cette URL.
  ///
  /// Porte un marqueur `recovery=1` : sans lui, un lien de **confirmation
  /// d'inscription** PKCE (`?code=…`) ouvert dans un autre navigateur serait pris
  /// pour un lien de récupération raté. Si GoTrue refusait l'URL (liste
  /// `additional_redirect_urls`) il retomberait sur `site_url` : le marqueur
  /// disparaît et on retrouve l'ancien comportement (accueil), sans régression.
  static String get recoveryRedirectUrl =>
      _withRecoveryMarker(_baseRedirectUrl);

  static String _withRecoveryMarker(String base) {
    try {
      final u = Uri.parse(base);
      return u
          .replace(queryParameters: {...u.queryParameters, 'recovery': '1'})
          .toString();
    } catch (_) {
      return base;
    }
  }

  static String get _baseRedirectUrl {
    const dev = 'http://localhost:44785/';
    String configured = dev;
    try {
      final key = EnvConfig.isProd
          ? 'URL_EMAIL_CONFIRMATION_PROD'
          : 'URL_EMAIL_CONFIRMATION_DEV';
      final v =
          dotenv.maybeGet(key) ?? dotenv.maybeGet('URL_EMAIL_CONFIRMATION');
      if (v != null && v.trim().isNotEmpty) configured = v.trim();
    } catch (_) {
      configured = dev;
    }
    // Sur le web, le lien doit revenir à l'ORIGINE d'où la demande est faite :
    // le code PKCE est stocké dans le navigateur par origine (localStorage), donc
    // un lien demandé depuis 127.0.0.1 mais redirigé vers localhost échouait en
    // « Lien expiré ». Voir [resolveRedirectBase].
    String? origin;
    if (kIsWeb) {
      try {
        origin = Uri.base.origin;
      } catch (_) {
        origin = null;
      }
    }
    return resolveRedirectBase(configured: configured, currentOrigin: origin);
  }

  /// Origines de bouclage équivalentes (même machine) pour lesquelles on peut
  /// remplacer l'hôte configuré par celui de la page courante.
  static const _loopbackHosts = {'localhost', '127.0.0.1'};

  /// Base de redirection effective : l'origine de la page courante
  /// ([currentOrigin]) **uniquement** si elle désigne la même application que
  /// l'URL configurée — même origine, ou même schéma + même port avec un hôte de
  /// bouclage différent (`localhost` ↔ `127.0.0.1`, tous deux autorisés dans
  /// `additional_redirect_urls` de `supabase/config.toml`). Toute autre origine
  /// (domaine inconnu, autre port, prod) → l'URL configurée, jamais une origine
  /// arbitraire : GoTrue la refuserait de toute façon et on ne veut pas que
  /// l'e-mail puisse pointer ailleurs.
  @visibleForTesting
  static String resolveRedirectBase({
    required String configured,
    String? currentOrigin,
  }) {
    if (currentOrigin == null || currentOrigin.isEmpty) return configured;
    try {
      final conf = Uri.parse(configured);
      final cur = Uri.parse(currentOrigin);
      if (!cur.hasScheme || cur.host.isEmpty) return configured;
      final samePort = cur.port == conf.port;
      final sameScheme = cur.scheme == conf.scheme;
      if (!samePort || !sameScheme) return configured;
      if (cur.host == conf.host) return configured;
      if (_loopbackHosts.contains(cur.host) &&
          _loopbackHosts.contains(conf.host)) {
        return conf.replace(host: cur.host).toString();
      }
    } catch (_) {
      // URL illisible → repli sur la configuration.
    }
    return configured;
  }

  static GoTrueClient get _auth => Supabase.instance.client.auth;

  /// Parcours du nouveau backend (cible `pg`) — remplaçable en test.
  @visibleForTesting
  static PgAuthFlow Function()? pgFlowOverride;

  static PgAuthFlow get _pgFlow => (pgFlowOverride ?? () => AuthService.pgFlow)();

  /// Session active ? (à la réception d'un lien de récupération valide,
  /// supabase_flutter ouvre une session temporaire.)
  static bool get hasSession => _auth.currentSession != null;

  static bool _isRateLimit(AuthException e) {
    final code = e.code ?? '';
    final msg = e.message.toLowerCase();
    return code == 'over_email_send_rate_limit' ||
        code == 'over_request_rate_limit' ||
        code == 'email_rate_limit_exceeded' ||
        e.statusCode == '429' ||
        msg.contains('rate limit') ||
        msg.contains('security purposes');
  }

  /// Envoie le lien de réinitialisation. Un compte inconnu **n'est pas une
  /// erreur** (GoTrue répond pareil) : seuls réseau, limite de débit et pannes
  /// serveur sont signalés — aucun ne dépend de l'existence du compte.
  ///
  /// **Pourquoi la limite de 60 s.** Supabase utilise le flux PKCE : chaque
  /// demande écrit un *code verifier* dans le stockage du navigateur
  /// (`flutter.supabase.auth.token-code-verifier`), **écrasant** le précédent.
  /// Le lien du premier e-mail ne peut alors plus être échangé (« lien expiré »).
  /// Une 2e demande pour la même adresse dans la minute (double-clic, impatience)
  /// n'envoie donc rien et répond **exactement** comme un succès : le premier
  /// e-mail reste valable, et la réponse ne dépend pas de l'existence du compte.
  static Future<PasswordResult> sendResetEmail(String email) async {
    if (_resetThrottled(email)) {
      return const PasswordResult.success(neutralResetMessage);
    }
    try {
      await _auth
          .resetPasswordForEmail(email.trim(), redirectTo: recoveryRedirectUrl)
          .timeout(const Duration(seconds: 20));
      _lastResetSent[email.trim().toLowerCase()] = clock();
      return const PasswordResult.success(neutralResetMessage);
    } on AuthRetryableFetchException {
      return const PasswordResult.failure(_networkMessage);
    } on TimeoutException {
      return const PasswordResult.failure(_networkMessage);
    } on AuthException catch (e) {
      if (_isRateLimit(e)) {
        return const PasswordResult.failure(_rateLimitMessage);
      }
      return const PasswordResult.failure(
        "Impossible d'envoyer l'e-mail pour le moment. Réessayez plus tard.",
      );
    } catch (_) {
      // Erreur réseau « brute » (CORS, hors-ligne…) avant toute réponse.
      return const PasswordResult.failure(_networkMessage);
    }
  }

  /// Définit un nouveau mot de passe pour la session courante (récupération
  /// ou changement).
  ///
  /// [completeInvitation] : fin d'inscription d'un locataire invité — sur
  /// Supabase on baisse aussi le drapeau `needs_completion` ; sur le nouveau
  /// backend c'est `POST /password/change` qui le fait (session de lien).
  static Future<PasswordResult> updatePassword(
    String newPassword, {
    bool completeInvitation = false,
  }) async {
    // Nouveau backend : `PUT /user` refuse la senha (422) — c'est
    // `POST /auth/v1/password/change` (session issue d'un lien, sans ancien
    // mot de passe pendant 15 min).
    if (EnvConfig.usesOwnBackend) {
      return _pgFlow.changePassword(newPassword: newPassword);
    }
    if (!hasSession) {
      return const PasswordResult.failure(
        'Lien expiré ou déjà utilisé.',
        sessionExpired: true,
      );
    }
    try {
      await _auth
          .updateUser(
            UserAttributes(
              password: newPassword,
              data: completeInvitation ? {'needs_completion': false} : null,
            ),
          )
          .timeout(const Duration(seconds: 20));
      return const PasswordResult.success(changedMessage);
    } on AuthRetryableFetchException {
      return const PasswordResult.failure(_networkMessage);
    } on TimeoutException {
      return const PasswordResult.failure(_networkMessage);
    } on AuthException catch (e) {
      final code = e.code ?? '';
      final msg = e.message.toLowerCase();
      if (code == 'same_password' || msg.contains('different from the old')) {
        return const PasswordResult.failure(
          "Le nouveau mot de passe doit être différent de l'ancien.",
        );
      }
      if (code == 'reauthentication_needed' ||
          code == 'reauthentication_not_valid') {
        return const PasswordResult.failure(
          'Pour votre sécurité, reconnectez-vous puis réessayez de changer '
          'votre mot de passe.',
        );
      }
      if (code == 'weak_password') {
        return const PasswordResult.failure(
          'Mot de passe trop faible. Choisissez-en un plus sécurisé.',
        );
      }
      if (_isRateLimit(e)) {
        return const PasswordResult.failure(_rateLimitMessage);
      }
      if (e is AuthSessionMissingException ||
          code == 'session_not_found' ||
          code == 'session_expired' ||
          code == 'bad_jwt' ||
          e.statusCode == '401' ||
          e.statusCode == '403') {
        return const PasswordResult.failure(
          'Lien expiré ou déjà utilisé.',
          sessionExpired: true,
        );
      }
      return const PasswordResult.failure(
        'Impossible de modifier le mot de passe. Réessayez.',
      );
    } catch (_) {
      return const PasswordResult.failure(_networkMessage);
    }
  }

  /// Endpoint GoTrue de vérification d'un mot de passe (`grant_type=password`).
  static Uri _tokenEndpoint(String baseUrl) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/auth/v1/token?grant_type=password');
  }

  /// Vérifie le mot de passe actuel par un **POST HTTP direct** à GoTrue
  /// (`/auth/v1/token?grant_type=password`) — aucun client gotrue/supabase.
  ///
  /// **Pourquoi pas un `SupabaseClient` éphémère** (ancienne version) : sur le
  /// web, tous les clients d'un même hôte partagent le `BroadcastChannel`
  /// `sb-<hôte>-auth-token`. Le `signInWithPassword` / `signOut` du client
  /// éphémère y émettaient `SIGNED_IN` / `SIGNED_OUT`, que le client principal
  /// recevait : la personne était déconnectée et le nouveau mot de passe jamais
  /// appliqué (bug S2-21). Ici, rien ne touche à l'état d'authentification : la
  /// réponse (jetons compris) est ignorée, seul le code HTTP compte.
  ///
  /// Ne lève **jamais** : renvoie [PasswordVerification]. Le mot de passe n'est
  /// ni journalisé ni repris dans un message.
  @visibleForTesting
  static Future<PasswordVerification> verifyCurrentPassword({
    required String email,
    required String password,
    required String baseUrl,
    required String anonKey,
    http.Client? client,
  }) async {
    final c = client ?? httpClientFactory();
    try {
      final res = await c
          .post(
            _tokenEndpoint(baseUrl),
            headers: {'apikey': anonKey, 'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) return PasswordVerification.ok;
      if (res.statusCode == 429) return PasswordVerification.rateLimited;
      if (res.statusCode == 400 || res.statusCode == 401) {
        // `invalid_grant` / `invalid_credentials` : mot de passe incorrect.
        return PasswordVerification.wrong;
      }
      return PasswordVerification.error;
    } on TimeoutException {
      return PasswordVerification.network;
    } catch (_) {
      // Hors-ligne, CORS, DNS… avant toute réponse.
      return PasswordVerification.network;
    } finally {
      c.close();
    }
  }

  /// Changement depuis « Mon Profil » : vérifie d'abord l'ancien mot de passe
  /// (POST direct, voir [verifyCurrentPassword]), puis applique le nouveau sur
  /// la session courante (client principal, jamais déconnecté).
  static Future<PasswordResult> changePassword({
    required String current,
    required String next,
  }) async {
    // Nouveau backend : une seule requête (l'ancien mot de passe est vérifié
    // côté serveur, sans passer par `/token` : pas de double délai progressif).
    if (EnvConfig.usesOwnBackend) {
      return _pgFlow.changePassword(newPassword: next, currentPassword: current);
    }
    final email = _auth.currentUser?.email;
    if (email == null || email.isEmpty) {
      return const PasswordResult.failure(
        'Session expirée. Reconnectez-vous pour changer votre mot de passe.',
      );
    }
    String url, key;
    try {
      url = EnvConfig.supabaseUrl;
      key = EnvConfig.supabaseAnonKey;
    } catch (_) {
      return const PasswordResult.failure(
        'Impossible de modifier le mot de passe. Réessayez.',
      );
    }
    return changePasswordFor(
      email: email,
      current: current,
      next: next,
      baseUrl: url,
      anonKey: key,
    );
  }

  /// Cœur de [changePassword], sans dépendance à `Supabase.instance` (testable).
  @visibleForTesting
  static Future<PasswordResult> changePasswordFor({
    required String email,
    required String current,
    required String next,
    required String baseUrl,
    required String anonKey,
    http.Client? client,
    Future<PasswordResult> Function(String)? apply,
  }) async {
    final check = await verifyCurrentPassword(
      email: email,
      password: current,
      baseUrl: baseUrl,
      anonKey: anonKey,
      client: client,
    );
    switch (check) {
      case PasswordVerification.ok:
        break;
      case PasswordVerification.wrong:
        return const PasswordResult.failure('Ancien mot de passe incorrect.');
      case PasswordVerification.rateLimited:
        return const PasswordResult.failure(_rateLimitMessage);
      case PasswordVerification.network:
        return const PasswordResult.failure(_networkMessage);
      case PasswordVerification.error:
        return const PasswordResult.failure(
          'Impossible de vérifier le mot de passe actuel. Réessayez.',
        );
    }
    try {
      return await (apply ?? updatePassword)(next);
    } catch (_) {
      return const PasswordResult.failure(_networkMessage);
    }
  }
}
