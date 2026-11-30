import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/cache/realtime_protocol.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/cache/sse_frame_parser.dart';

import 'fake_realtime_rig.dart';

/// Décisions pures du tempo réel (E9b) : quadro → signal → préfixes de cache,
/// et temporisation de reconnexion. Aucune rampe réseau.
SseFrame f(String event, String data, {String? id}) =>
    SseFrame(event: event, data: data, id: id);

const tables = {
  'Demandes_Contact': CacheKeys.demandes,
  'Notifications': CacheKeys.notifications,
  'Messages': CacheKeys.messages,
};

void main() {
  group('parseSignal', () {
    test('change valide → table, opération, id de ligne et id de curseur', () {
      final s = parseSignal(
        f('change', '{"table":"Messages","op":"INSERT","id":123}', id: 'k.41'),
      );
      expect(s, isA<RealtimeChange>());
      final c = s as RealtimeChange;
      expect(c.table, 'Messages');
      expect(c.op, 'INSERT');
      expect(c.rowId, 123);
      expect(c.eventId, 'k.41');
    });

    test('change illisible → resync (le plus sûr : tout relire)', () {
      expect(parseSignal(f('change', 'pas du json')), isA<RealtimeResync>());
      expect(parseSignal(f('change', '[1]')), isA<RealtimeResync>());
      expect(parseSignal(f('change', '{"op":"INSERT"}')), isA<RealtimeResync>());
    });

    test('resync → raison', () {
      final s = parseSignal(f('resync', '{"reason":"overflow"}'));
      expect((s as RealtimeResync).reason, 'overflow');
      expect(
        (parseSignal(f('resync', '')) as RealtimeResync).reason,
        'unknown',
      );
    });

    test('ready → resumed, heartbeat, expires_at', () {
      final s = parseSignal(
        f(
          'ready',
          '{"resumed":true,"heartbeat_seconds":15,"expires_at":1790000000}',
        ),
      );
      final r = s as RealtimeReady;
      expect(r.resumed, isTrue);
      expect(r.heartbeatSeconds, 15);
      expect(r.expiresAt, DateTime.fromMillisecondsSinceEpoch(
        1790000000 * 1000,
        isUtc: true,
      ));
    });

    test('ready illisible → resumed:false (invalide tout, jamais rien)', () {
      final r = parseSignal(f('ready', 'x')) as RealtimeReady;
      expect(r.resumed, isFalse);
      expect(r.expiresAt, isNull);
    });

    test('bye → raison ; événement inconnu → null', () {
      expect(
        (parseSignal(f('bye', '{"reason":"token_expired"}')) as RealtimeBye)
            .reason,
        'token_expired',
      );
      expect(parseSignal(f('message', 'x')), isNull);
      expect(parseSignal(f('truc', '{}')), isNull);
    });
  });

  group('prefixesToInvalidate', () {
    test('change → le préfixe de SA table seulement', () {
      expect(
        prefixesToInvalidate(
          const RealtimeChange(table: 'Messages', op: 'INSERT'),
          tables,
        ),
        {CacheKeys.messages},
      );
      expect(
        prefixesToInvalidate(
          const RealtimeChange(table: 'Notifications', op: 'UPDATE'),
          tables,
        ),
        {CacheKeys.notifications},
      );
      expect(
        prefixesToInvalidate(
          const RealtimeChange(table: 'Demandes_Contact', op: 'DELETE'),
          tables,
        ),
        {CacheKeys.demandes},
      );
    });

    test('change d\'une table inconnue → rien', () {
      expect(
        prefixesToInvalidate(
          const RealtimeChange(table: 'Autre', op: 'INSERT'),
          tables,
        ),
        isEmpty,
      );
    });

    test('resync → les 3 préfixes', () {
      expect(
        prefixesToInvalidate(const RealtimeResync('overflow'), tables),
        tables.values.toSet(),
      );
    });

    test('ready : resumed:false → les 3 ; resumed:true → rien (le serveur a rejoué)',
        () {
      expect(
        prefixesToInvalidate(const RealtimeReady(resumed: false), tables),
        tables.values.toSet(),
      );
      expect(
        prefixesToInvalidate(const RealtimeReady(resumed: true), tables),
        isEmpty,
      );
    });

    test('bye → rien', () {
      expect(
        prefixesToInvalidate(const RealtimeBye('token_expired'), tables),
        isEmpty,
      );
    });
  });

  group('RealtimeBackoff', () {
    test('1 s → 30 s, doublé à chaque échec, plafonné', () {
      final b = RealtimeBackoff(random: FixedRandom(1)); // sans réduction
      final seen = [for (var i = 0; i < 8; i++) b.next().inMilliseconds];
      expect(seen, [1000, 2000, 4000, 8000, 16000, 30000, 30000, 30000]);
    });

    test('jitter : entre la moitié et la totalité de la base', () {
      final low = RealtimeBackoff(random: FixedRandom(0));
      expect(low.next().inMilliseconds, 500);
      final b = RealtimeBackoff(random: Random(7));
      for (var i = 0; i < 200; i++) {
        final n = b.attempts;
        final d = b.next();
        final base = min(30000, 1000 * pow(2, min(n, 10)).toInt());
        expect(d.inMilliseconds, inInclusiveRange(base ~/ 2, base));
        if (n > 8) b.reset();
      }
    });

    test('reset() repart de 1 s', () {
      final b = RealtimeBackoff(random: FixedRandom(1));
      b.next();
      b.next();
      b.reset();
      expect(b.next().inMilliseconds, 1000);
    });

    test('429 : plancher long (30 s), Retry-After respecté, jitter vers le haut',
        () {
      final r1 = RealtimeBackoff(random: FixedRandom(0));
      expect(r1.nextRateLimited(retryAfterSeconds: 10).inSeconds, 30);
      expect(r1.nextRateLimited(retryAfterSeconds: 10).inSeconds, 60);
      expect(r1.nextRateLimited(retryAfterSeconds: 10).inSeconds, 120);
      expect(r1.nextRateLimited(retryAfterSeconds: 10).inSeconds, 240);
      expect(r1.nextRateLimited(retryAfterSeconds: 10).inSeconds, 300); // plafond
      final r2 = RealtimeBackoff(random: FixedRandom(0));
      expect(r2.nextRateLimited(retryAfterSeconds: 90).inSeconds, 90);
      final r3 = RealtimeBackoff(random: FixedRandom(1));
      expect(r3.nextRateLimited().inMilliseconds, 45000); // 30 s × 1,5
    });

    test('429 : Retry-After absurde est plafonné ; reset() oublie les 429', () {
      final b = RealtimeBackoff(random: FixedRandom(0));
      expect(b.nextRateLimited(retryAfterSeconds: 999999).inSeconds, 300);
      b.reset();
      expect(b.nextRateLimited(retryAfterSeconds: null).inSeconds, 30);
    });
  });

  test('parseRetryAfter : secondes entières ; date HTTP/valeur absurde → null',
      () {
    expect(parseRetryAfter('10'), 10);
    expect(parseRetryAfter(' 10 '), 10);
    expect(parseRetryAfter('Wed, 21 Oct 2026 07:28:00 GMT'), isNull);
    expect(parseRetryAfter('-5'), isNull);
    expect(parseRetryAfter(null), isNull);
  });
}
