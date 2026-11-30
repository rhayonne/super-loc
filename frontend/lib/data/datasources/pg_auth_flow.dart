import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

/// Issue de l'échange d'un lien (`POST /auth/v1/redeem`).
enum RedeemStatus {
  /// Session **normale** ouverte et adoptée par le client (récupération,
  /// invitation, déblocage de connexion).
  signedIn,

  /// Confirmation d'inscription : session **limitée** gardée **en mémoire** —
  /// il faut maintenant choisir le mot de passe ([PgAuthFlow.completeFirstPassword]).
  setupRequired,

  /// Lien périmé / déjà utilisé (`otp_expired`).
  expired,

  /// Échec sans verdict sur le lien (réseau, 429, panne) : message prêt à
  /// afficher. Le lien n'est pas forcément perdu.
  failed,
}

class RedeemOutcome {
  final RedeemStatus status;
  final AuthLinkKind? kind;
  final bool needsCompletion;
  final String? message;

  const RedeemOutcome._(
    this.status, {
    this.kind,
    this.needsCompletion = false,
    this.message,
  });

  @visibleForTesting
  const RedeemOutcome.test(
    RedeemStatus status, {
    AuthLinkKind? kind,
    bool needsCompletion = false,
  }) : this._(status, kind: kind, needsCompletion: needsCompletion);

  const RedeemOutcome.expired({AuthLinkKind? kind})
    : this._(RedeemStatus.expired, kind: kind);

  const RedeemOutcome.failed(String message)
    : this._(RedeemStatus.failed, message: message);
}

/// Orchestration du parcours d'auth du **nouveau backend** (cible `pg`).
///
/// Aucune dépendance à `Supabase.instance` : tout ce qui touche le client
/// gotrue (adopter une session, lire le jeton courant, rafraîchir
/// l'utilisateur) est **injecté** par `AuthService`, ce qui rend le parcours
/// testable avec un `MockClient`. Voir `docs/infra/BACKEND_SPRING.md` § 10.
///
/// Règles qui valent le détour :
/// - la session **limitée** (confirmation d'inscription) ne passe **jamais** par
///   `setSession` : le `signedIn` qui en résulterait lancerait Realtime,
///   permissions, thème, `log-connection` et `AuthGate`, tous refusés (401) ;
///   elle vit ici, en mémoire, le temps d'un `POST /password/set` ;
/// - seule la session **finale** renvoyée par `/password/set` est adoptée ;
/// - le jeton d'un lien n'est échangé qu'une fois (voir [AuthLink.once]).
class PgAuthFlow {
  final PgAuthApi api;

  /// Adopte une session (`auth.setSession(refresh, accessToken: access)`).
  final Future<void> Function(String refreshToken, String accessToken)
  adoptSession;

  /// Jeton d'accès de la session courante, ou `null` (pas connecté).
  final String? Function() currentAccessToken;

  /// Après le 1er mot de passe (session finale en place) : ex. prévenir
  /// l'administrateur d'un nouveau propriétaire. **Best-effort**.
  final Future<void> Function() afterFirstPassword;

  /// Recharge l'utilisateur de la session (métadonnées fraîches, notamment
  /// `needs_completion`) après un changement de mot de passe. Best-effort.
  final Future<void> Function() refreshUser;

  PgAuthFlow({
    required this.api,
    required this.adoptSession,
    required this.currentAccessToken,
    required this.afterFirstPassword,
    required this.refreshUser,
  });

  String? _setupToken;

  /// Une session limitée attend le choix du mot de passe ?
  bool get hasPendingSetup => _setupToken != null;

  /// Oublie la session limitée (déconnexion, abandon).
  void clearPendingSetup() => _setupToken = null;

  // ── Échange d'un lien ─────────────────────────────────────────────────────

  Future<RedeemOutcome> redeem(AuthLink link) async {
    final PgRedeemResult r;
    try {
      r = await api.redeem(token: link.token, kind: link.rawKind);
    } on PgAuthException catch (e) {
      // 400 otp_expired = verdict sur le lien. Tout autre 4xx (429…) n'en est
      // pas un : on ne dit « lien expiré » que quand le serveur le dit.
      if (e.code == 'otp_expired') {
        return RedeemOutcome.expired(kind: link.kind);
      }
      return RedeemOutcome.failed(authErrorMessage(e));
    } on AuthException catch (e) {
      return RedeemOutcome.failed(authErrorMessage(e));
    } catch (e) {
      return RedeemOutcome.failed(authErrorMessage(e));
    }

    // Le type annoncé par le SERVEUR prévaut sur celui de l'URL.
    final kind = AuthLinkKind.tryParse(r.kind) ?? link.kind;

    if (r.passwordSetupRequired) {
      _setupToken = r.accessToken;
      return RedeemOutcome._(
        RedeemStatus.setupRequired,
        kind: kind,
        needsCompletion: r.needsCompletion,
      );
    }
    try {
      await adoptSession(r.refreshToken, r.accessToken);
    } catch (e) {
      return RedeemOutcome.failed(authErrorMessage(e));
    }
    return RedeemOutcome._(
      RedeemStatus.signedIn,
      kind: kind,
      needsCompletion: r.needsCompletion,
    );
  }

  // ── Premier mot de passe (suite d'une confirmation) ───────────────────────

  Future<PasswordResult> completeFirstPassword(String password) async {
    final lim = _setupToken;
    if (lim == null) {
      return const PasswordResult.failure(
        'Lien expiré ou déjà utilisé.',
        sessionExpired: true,
      );
    }
    try {
      final s = await api.passwordSet(password: password, accessToken: lim);
      _setupToken = null;
      await adoptSession(s.refreshToken, s.accessToken);
    } on PgAuthException catch (e) {
      final r = _mapPasswordError(e);
      // La limitée est morte (vencida, déjà consommée) : inutile de la garder.
      if (r.sessionExpired) _setupToken = null;
      return r;
    } catch (e) {
      return PasswordResult.failure(authErrorMessage(e));
    }
    // Session finale en place. Best-effort : un échec ici ne défait pas la
    // création du compte.
    try {
      await afterFirstPassword();
    } catch (_) {}
    return const PasswordResult.success(
      'Mot de passe enregistré. Votre compte est prêt.',
    );
  }

  // ── Changement de mot de passe ────────────────────────────────────────────

  /// `POST /password/change` avec la session courante. [currentPassword] absent
  /// = session issue d'un lien récent (invitation / récupération, ≤ 15 min).
  Future<PasswordResult> changePassword({
    required String newPassword,
    String? currentPassword,
  }) async {
    final token = currentAccessToken();
    if (token == null) {
      return const PasswordResult.failure(
        'Lien expiré ou déjà utilisé.',
        sessionExpired: true,
      );
    }
    try {
      await api.passwordChange(
        newPassword: newPassword,
        currentPassword: currentPassword,
        accessToken: token,
      );
    } on PgAuthException catch (e) {
      return _mapPasswordError(e, hadCurrentPassword: currentPassword != null);
    } catch (e) {
      return PasswordResult.failure(authErrorMessage(e));
    }
    try {
      await refreshUser();
    } catch (_) {}
    return const PasswordResult.success(PasswordService.changedMessage);
  }

  PasswordResult _mapPasswordError(
    PgAuthException e, {
    bool hadCurrentPassword = false,
  }) {
    final code = e.code ?? '';
    final status = e.statusCode ?? '';
    if (code == 'weak_password') {
      return const PasswordResult.failure(
        'Mot de passe trop faible. Choisissez-en un plus sécurisé.',
      );
    }
    if (code == 'same_password') {
      return const PasswordResult.failure(
        "Le nouveau mot de passe doit être différent de l'ancien.",
      );
    }
    if (code == 'invalid_credentials' && hadCurrentPassword) {
      return const PasswordResult.failure('Ancien mot de passe incorrect.');
    }
    if (status == '429') {
      return PasswordResult.failure(authErrorMessage(e));
    }
    if (code == 'reauthentication_needed' && hadCurrentPassword) {
      return const PasswordResult.failure(
        'Pour votre sécurité, reconnectez-vous puis réessayez de changer '
        'votre mot de passe.',
      );
    }
    // 401/403 sans ancien mot de passe : le lien (session de 15 min / limitée
    // de 30 min) a vieilli ou a été consommé.
    if (status == '401' || status == '403') {
      return const PasswordResult.failure(
        'Lien expiré ou déjà utilisé.',
        sessionExpired: true,
      );
    }
    return const PasswordResult.failure(
      'Impossible de modifier le mot de passe. Réessayez.',
    );
  }
}

/// Consome um lien `?ott=&k=` de [uri] : (1) lê, (2) tira `ott`/`k` da URL via
/// [replaceUrl] **antes** de qualquer rede, (3) troca o jeton **uma única vez**
/// via [redeem]. Devolve `null` quando não há lien (ou já foi consumido).
Future<RedeemOutcome?> consumeAuthLink(
  Uri uri, {
  required void Function(Uri cleaned) replaceUrl,
  required Future<RedeemOutcome> Function(AuthLink link) redeem,
}) async {
  final link = AuthLink.fromUri(uri);
  if (link == null || !AuthLink.once(link.token)) return null;
  replaceUrl(AuthLink.cleaned(uri));
  return redeem(link);
}
