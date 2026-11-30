import 'package:flutter/foundation.dart' show visibleForTesting;

/// Nature d'un lien reçu par e-mail (paramètre `k` de `?ott=…&k=…`).
enum AuthLinkKind {
  /// Confirmation d'inscription : ouvre une session **limitée** (30 min) qui
  /// ne sert qu'à choisir le premier mot de passe.
  confirmation,

  /// « Mot de passe oublié » (ou compte sans mot de passe).
  recovery,

  /// Invitation d'un locataire par son bailleur.
  invite,

  /// Déblocage de connexion (trop d'échecs répartis, E4c).
  loginUnlock;

  static AuthLinkKind? tryParse(String? raw) => switch (raw) {
    'confirmation' => AuthLinkKind.confirmation,
    'recovery' => AuthLinkKind.recovery,
    // `invite` est la valeur du backend (`TokenKind.INVITE`) ; `invitation`
    // est tolérée (nom employé dans le cahier des charges de l'E6).
    'invite' || 'invitation' => AuthLinkKind.invite,
    'login_unlock' => AuthLinkKind.loginUnlock,
    _ => null,
  };
}

/// Lien d'authentification à usage unique du **nouveau backend** :
/// `<APP_URL>/?ott=<jeton>&k=<type>` (le jeton remplace le `/verify` de GoTrue).
///
/// Le jeton est un secret d'une seule utilisation : [cleaned] le retire de
/// l'URL (et de l'historique du navigateur) **avant** l'appel réseau, et [once]
/// empêche de le poster deux fois (le 2e POST répondrait `otp_expired` et
/// ferait croire à tort que le lien est périmé).
class AuthLink {
  final String token;

  /// Valeur brute de `k` (peut être inconnue du client).
  final String? rawKind;

  const AuthLink({required this.token, this.rawKind});

  AuthLinkKind? get kind => AuthLinkKind.tryParse(rawKind);

  /// Alphabet base64url, sans rien d'autre : tout le reste est refusé (on ne
  /// transmet jamais au réseau une valeur fabriquée dans l'URL).
  static final RegExp _tokenShape = RegExp(r'^[A-Za-z0-9_-]{1,512}$');

  static AuthLink? fromUri(Uri uri) {
    final t = uri.queryParameters['ott'];
    if (t == null || !_tokenShape.hasMatch(t)) return null;
    final k = uri.queryParameters['k'];
    return AuthLink(token: t, rawKind: (k == null || k.isEmpty) ? null : k);
  }

  /// [uri] sans `ott` ni `k` (le reste — `recovery=1`, `tour=…` — est gardé).
  static Uri cleaned(Uri uri) {
    final q = {...uri.queryParameters}
      ..remove('ott')
      ..remove('k');
    // `Uri.replace(queryParameters: null)` GARDERAIT l'ancienne query : on
    // reconstruit l'URI pour pouvoir la supprimer entièrement.
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host.isEmpty ? null : uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
      queryParameters: q.isEmpty ? null : q,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    );
  }

  static final Set<String> _seen = {};

  /// `true` la **première** fois qu'on voit [token] (et le mémorise), `false`
  /// ensuite : à utiliser pour ne poster un jeton qu'une fois, même si l'app
  /// reconstruit (`initState` rejoué, hot restart…).
  static bool once(String token) => _seen.add(token);

  @visibleForTesting
  static void debugReset() => _seen.clear();
}
