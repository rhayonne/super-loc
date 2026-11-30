import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

/// Mémorise le dernier `Retry-After` d'un **429** pour que `authErrorMessage`
/// puisse dire « réessayez dans N s ».
///
/// Pourquoi : `gotrue-dart` ne conserve **pas** les en-têtes de réponse — un
/// 429 du login (délai progressif du backend, `docs/infra/BACKEND_SPRING.md`
/// § 9.7) lui arrive sans sa durée. [RetryAfterClient], branché sur
/// `Supabase.initialize(httpClient:)`, la relève au passage.
///
/// Valeur **à usage unique** et **périssable** ([ttl]) : un `Retry-After` d'il y
/// a une minute n'a aucun rapport avec l'erreur affichée maintenant.
class RetryAfterTracker {
  RetryAfterTracker._();

  static const Duration ttl = Duration(seconds: 10);

  static int? _seconds;
  static DateTime? _at;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static void record(int seconds) {
    if (seconds <= 0) return;
    _seconds = seconds;
    _at = clock();
  }

  /// Renvoie (et efface) la durée si elle est récente, sinon `null`.
  static int? take() {
    final s = _seconds, at = _at;
    clear();
    if (s == null || at == null) return null;
    return clock().difference(at) <= ttl ? s : null;
  }

  static void clear() {
    _seconds = null;
    _at = null;
  }
}

/// Enveloppe un client HTTP et note le `Retry-After` de chaque réponse 429.
class RetryAfterClient extends http.BaseClient {
  final http.Client _inner;
  RetryAfterClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final res = await _inner.send(request);
    if (res.statusCode == 429) {
      final s = int.tryParse(res.headers['retry-after'] ?? '');
      if (s != null) RetryAfterTracker.record(s);
    }
    return res;
  }

  @override
  void close() => _inner.close();
}
