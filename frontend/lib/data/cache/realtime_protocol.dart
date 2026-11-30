import 'dart:convert';
import 'dart:math';

import 'package:habitafrance/data/cache/sse_frame_parser.dart';

/// Ce que le serveur dit sur le flux `GET /realtime/v1/stream`
/// (`docs/infra/BACKEND_SPRING.md` § 13.2) — **sans** notion de réseau ni de
/// cache : le client SSE (`RealtimeSseClient`) les produit, le service les
/// transforme en invalidations.
sealed class RealtimeSignal {
  const RealtimeSignal();
}

/// Une ligne a changé dans [table] (le contenu, lui, vient de PostgREST sous
/// RLS : le flux ne porte que « quoi / quelle opération / quel id »).
class RealtimeChange extends RealtimeSignal {
  final String table;
  final String op;
  final int? rowId;

  /// `id:` du quadro (curseur `Last-Event-ID`), si présent.
  final String? eventId;
  const RealtimeChange({
    required this.table,
    required this.op,
    this.rowId,
    this.eventId,
  });
}

/// Quelque chose s'est perdu (débordement, source coupée, curseur périmé) :
/// tout relire.
class RealtimeResync extends RealtimeSignal {
  final String reason;
  const RealtimeResync(this.reason);
}

/// 1er quadro d'une connexion. `resumed: false` = le curseur n'a pas été
/// repris (ou connexion neuve) → tout invalider ; `true` = le serveur a rejoué
/// ce qui manquait.
class RealtimeReady extends RealtimeSignal {
  final bool resumed;
  final int? heartbeatSeconds;

  /// `exp` du JWT (le serveur ferme à cet instant).
  final DateTime? expiresAt;
  const RealtimeReady({
    required this.resumed,
    this.heartbeatSeconds,
    this.expiresAt,
  });
}

/// Le serveur ferme (`token_expired`, `session_ended`, `server_shutdown`).
class RealtimeBye extends RealtimeSignal {
  final String reason;
  const RealtimeBye(this.reason);
}

Map<String, Object?>? _json(String data) {
  try {
    final v = jsonDecode(data);
    return v is Map<String, Object?> ? v : null;
  } catch (_) {
    return null;
  }
}

/// Quadro SSE → signal. `null` = quadro à ignorer (événement inconnu).
///
/// Un `change`/`ready` illisible n'est **jamais** ignoré : on le traite comme
/// « on ne sait plus » (resync / `resumed: false`), c'est-à-dire qu'on relit
/// tout — un cache périmé serait pire qu'un rechargement de trop.
RealtimeSignal? parseSignal(SseFrame frame) {
  final j = _json(frame.data);
  switch (frame.event) {
    case 'change':
      final table = j?['table'];
      final op = j?['op'];
      if (table is! String || op is! String) {
        return const RealtimeResync('bad_frame');
      }
      final id = j?['id'];
      return RealtimeChange(
        table: table,
        op: op,
        rowId: id is int ? id : null,
        eventId: frame.id,
      );
    case 'resync':
      final r = j?['reason'];
      return RealtimeResync(r is String ? r : 'unknown');
    case 'ready':
      final exp = j?['expires_at'];
      final hb = j?['heartbeat_seconds'];
      return RealtimeReady(
        resumed: j?['resumed'] == true,
        heartbeatSeconds: hb is int ? hb : null,
        expiresAt: exp is int
            ? DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true)
            : null,
      );
    case 'bye':
      final r = j?['reason'];
      return RealtimeBye(r is String ? r : 'unknown');
  }
  return null;
}

/// Préfixes de cache à invalider pour [signal] ([tables] : table → préfixe, la
/// source de vérité de `RealtimeService`).
///
/// - `change` → le préfixe de **sa** table (table inconnue → rien) ;
/// - `resync` → tous ;
/// - `ready` → tous si `resumed: false`, rien si `true` (le serveur a rejoué :
///   invalider à chaque rotation de jeton, toutes les ~15 min, annulerait
///   l'intérêt du curseur) ;
/// - `bye` → rien.
Set<String> prefixesToInvalidate(
  RealtimeSignal signal,
  Map<String, String> tables,
) => switch (signal) {
  RealtimeChange(:final table) =>
    tables[table] == null ? const {} : {tables[table]!},
  RealtimeResync() => tables.values.toSet(),
  RealtimeReady(:final resumed) => resumed ? const {} : tables.values.toSet(),
  RealtimeBye() => const {},
};

/// `Retry-After` en secondes entières (`null` si absent, négatif ou en date
/// HTTP — le backend n'envoie que des secondes).
int? parseRetryAfter(String? raw) {
  final v = int.tryParse(raw?.trim() ?? '');
  return (v == null || v < 0) ? null : v;
}

/// Temporisation de reconnexion : 1 s → 30 s (×2 par échec) avec jitter
/// « équilibré » (entre la moitié et la totalité de la base), pour que des
/// onglets/clients coupés ensemble ne reviennent pas tous au même instant.
///
/// Les 429 (limite de connexions) ont leur propre courbe, **longue** : plancher
/// 30 s, jusqu'à 5 min, jitter vers le haut — sinon plusieurs onglets se
/// disputant les 5 places s'expulseraient en boucle.
class RealtimeBackoff {
  final Random _random;
  final Duration min;
  final Duration max;
  int _attempts = 0;
  int _rateLimited = 0;

  RealtimeBackoff({
    Random? random,
    this.min = const Duration(seconds: 1),
    this.max = const Duration(seconds: 30),
  }) : _random = random ?? Random();

  /// Échecs consécutifs depuis le dernier [reset].
  int get attempts => _attempts;

  Duration next() {
    final shift = _attempts > 20 ? 20 : _attempts;
    final baseMs = (min.inMilliseconds * (1 << shift)).clamp(
      min.inMilliseconds,
      max.inMilliseconds,
    );
    _attempts++;
    final ms = (baseMs * (0.5 + 0.5 * _random.nextDouble())).round();
    return Duration(milliseconds: ms);
  }

  static const _rateFloorSeconds = 30;
  static const _rateCeilSeconds = 300;

  Duration nextRateLimited({int? retryAfterSeconds}) {
    final ra = (retryAfterSeconds ?? 0).clamp(0, _rateCeilSeconds);
    final shift = _rateLimited > 4 ? 4 : _rateLimited;
    _rateLimited++;
    final base = (ra > _rateFloorSeconds ? ra : _rateFloorSeconds) * (1 << shift);
    final ms = (base * 1000 * (1 + 0.5 * _random.nextDouble())).round();
    return Duration(milliseconds: ms.clamp(ra * 1000, _rateCeilSeconds * 1000));
  }

  void reset() {
    _attempts = 0;
    _rateLimited = 0;
  }
}
