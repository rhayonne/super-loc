import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:habitafrance/data/cache/realtime_protocol.dart';
import 'package:habitafrance/data/cache/realtime_sse_client.dart';

import 'fake_realtime_rig.dart';

/// Cliente SSE (E9b) sem rede: `MockClient.streaming` + relógio falso.
final url = Uri.parse('http://gw.test/realtime/v1/stream');

class Harness {
  final timers = FakeTimers();
  final server = FakeServer();
  final signals = <RealtimeSignal>[];
  final stops = <RealtimeStopReason>[];
  String? token = 'tok-1';
  int refreshCalls = 0;
  String? refreshTo = 'tok-2';
  int tokenCalls = 0;
  Object? tokenError;
  late final RealtimeSseClient client;

  Harness({double jitter = 1, bool withRefresh = true}) {
    client = RealtimeSseClient(
      url: url,
      tokenProvider: () async {
        tokenCalls++;
        if (tokenError != null) throw tokenError!;
        return token;
      },
      refreshToken: withRefresh
          ? () async {
              refreshCalls++;
              token = refreshTo;
              return refreshTo;
            }
          : null,
      onSignal: signals.add,
      clientFactory: server.clientFactory,
      timerFactory: timers.create,
      now: timers.now,
      random: FixedRandom(jitter),
      onStopped: stops.add,
    );
  }

  Iterable<RealtimeChange> get changes => signals.whereType<RealtimeChange>();
  Future<void> settle() => FakeTimers.settle();

  /// Faz o tempo passar COM heartbeats de 15 s (conexão saudável).
  Future<void> run(Conn c, Duration total) async {
    var left = total;
    while (left > Duration.zero) {
      final step = left < const Duration(seconds: 15)
          ? left
          : const Duration(seconds: 15);
      await timers.advance(step);
      c.heartbeat();
      await settle();
      left -= step;
    }
  }
}

void main() {
  test('1ª requisição: GET na URL, Bearer, Accept SSE, sem Last-Event-ID, sem apikey',
      () async {
    final h = Harness();
    final c = h.server.add(Conn());
    h.client.start();
    await h.settle();
    final r = h.server.requests.single;
    expect(r.method, 'GET');
    expect(r.url, url);
    expect(r.headers['Authorization'], 'Bearer tok-1');
    expect(r.headers['Accept'], 'text/event-stream');
    expect(r.headers.containsKey('Last-Event-ID'), isFalse);
    expect(r.headers.containsKey('apikey'), isFalse);
    await c.close();
    await h.client.stop();
  });

  test('start() duas vezes = uma só conexão', () async {
    final h = Harness();
    h.server.add(Conn());
    h.client.start();
    h.client.start();
    await h.settle();
    expect(h.server.requests, hasLength(1));
    await h.client.stop();
  });

  test('ready + change + heartbeat → sinais na ordem; guarda o id do último change',
      () async {
    final h = Harness();
    final c = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c.ready();
    c.heartbeat();
    c.change('Messages', 'e1.1', row: 7);
    c.change('Notifications', 'e1.2', op: 'UPDATE');
    await h.settle();
    expect(h.signals.map((s) => s.runtimeType), [
      RealtimeReady,
      RealtimeChange,
      RealtimeChange,
    ]);
    expect(h.changes.first.table, 'Messages');
    expect(h.changes.first.rowId, 7);
    expect(h.client.lastEventId, 'e1.2');
    expect(h.client.isConnected, isTrue);
    await h.client.stop();
  });

  test('fim do corpo → reconecta após backoff (1 s) com Last-Event-ID', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.change('Messages', 'e1.9');
    await h.settle();
    await c1.close();
    await h.settle();
    expect(h.server.requests, hasLength(1)); // ainda esperando o backoff
    expect(h.timers.pending.single, const Duration(seconds: 1));
    await h.timers.advance(const Duration(milliseconds: 999));
    expect(h.server.requests, hasLength(1));
    await h.timers.advance(const Duration(milliseconds: 2));
    expect(h.server.requests, hasLength(2));
    expect(h.server.requests[1].headers['Last-Event-ID'], 'e1.9');
    expect(h.server.clientsClosed, 1); // um cliente http novo por conexão
    expect(h.server.clientsCreated, 2);
    await c2.close();
    await h.client.stop();
  });

  test('bye token_expired → reconecta NA HORA (sem backoff) com o token atual',
      () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    await h.run(c1, const Duration(minutes: 14));
    c1.bye('token_expired');
    await c1.close();
    h.token = 'tok-renovado';
    await h.settle();
    expect(h.server.requests, hasLength(2));
    expect(h.server.requests[1].headers['Authorization'], 'Bearer tok-renovado');
    await c2.close();
    await h.client.stop();
  });

  test('bye session_ended → backoff normal (não martela o servidor)', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.bye('session_ended');
    await c1.close();
    await h.settle();
    expect(h.server.requests, hasLength(1));
    expect(h.timers.pending, isNotEmpty);
    await h.client.stop();
  });

  test('falhas de rede: 1 s, 2 s, 4 s, 8 s…', () async {
    final h = Harness();
    for (var i = 0; i < 4; i++) {
      h.server.add(Conn(sendError: Exception('offline')));
    }
    h.client.start();
    await h.settle();
    final waits = <Duration>[];
    for (var i = 0; i < 4; i++) {
      waits.add(h.timers.pending.single);
      await h.timers.advance(h.timers.pending.single);
    }
    expect(waits.map((d) => d.inSeconds), [1, 2, 4, 8]);
    await h.client.stop();
  });

  test('backoff só zera após conexão ESTÁVEL (≥ 5 s depois do ready)', () async {
    final h = Harness();
    // 1) falha → espera 1 s ; 2) ready mas cai em 1 s (instável) → próxima espera 2 s
    final fail = h.server.add(Conn(sendError: Exception('x')));
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    expect(fail.bodyCancelled, isFalse);
    expect(h.timers.pending.single, const Duration(seconds: 1));
    await h.timers.advance(const Duration(seconds: 1));
    c2.ready();
    await h.settle();
    await h.timers.advance(const Duration(seconds: 1));
    await c2.close();
    await h.settle();
    expect(h.timers.pending.single, const Duration(seconds: 2)); // não zerou
    // 3) conexão estável de 20 s → depois do fim, espera volta a 1 s.
    final c3 = h.server.add(Conn());
    await h.timers.advance(const Duration(seconds: 2));
    c3.ready();
    await h.settle();
    await h.timers.advance(const Duration(seconds: 20));
    await c3.close();
    await h.settle();
    expect(h.timers.pending.single, const Duration(seconds: 1));
    await h.client.stop();
  });

  test('resync apaga o cursor (a próxima conexão não manda Last-Event-ID)',
      () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.change('Messages', 'e1.5');
    c1.resync();
    await h.settle();
    expect(h.client.lastEventId, isNull);
    await c1.close();
    await h.settle();
    await h.timers.advance(const Duration(seconds: 2));
    expect(h.server.requests[1].headers.containsKey('Last-Event-ID'), isFalse);
    await c2.close();
    await h.client.stop();
  });

  group('401', () {
    test('renova a sessão UMA vez e tenta de novo na hora', () async {
      final h = Harness();
      h.server.add(Conn(status: 401));
      final c2 = h.server.add(Conn());
      h.client.start();
      await h.settle();
      expect(h.refreshCalls, 1);
      expect(h.server.requests, hasLength(2));
      expect(h.server.requests[1].headers['Authorization'], 'Bearer tok-2');
      expect(h.stops, isEmpty);
      await c2.close();
      await h.client.stop();
    });

    test('2º 401 seguido → PARA (sem laço) e avisa', () async {
      final h = Harness();
      h.server.add(Conn(status: 401));
      h.server.add(Conn(status: 401));
      h.server.add(Conn()); // jamais usada
      h.client.start();
      await h.settle();
      await h.timers.advance(const Duration(minutes: 5));
      expect(h.refreshCalls, 1);
      expect(h.server.requests, hasLength(2));
      expect(h.stops, [RealtimeStopReason.unauthorized]);
      expect(h.client.isRunning, isFalse);
      expect(h.timers.pending, isEmpty);
    });

    test('refresh falhou (null) → PARA', () async {
      final h = Harness();
      h.refreshTo = null;
      h.server.add(Conn(status: 401));
      h.client.start();
      await h.settle();
      expect(h.stops, [RealtimeStopReason.unauthorized]);
      expect(h.server.requests, hasLength(1));
    });

    test('sem refreshToken → PARA no 1º 401', () async {
      final h = Harness(withRefresh: false);
      h.server.add(Conn(status: 401));
      h.client.start();
      await h.settle();
      expect(h.stops, [RealtimeStopReason.unauthorized]);
    });

    test('um ready zera a trava: um 401 muito depois pode renovar de novo',
        () async {
      final h = Harness();
      h.server.add(Conn(status: 401));
      final c2 = h.server.add(Conn());
      h.client.start();
      await h.settle();
      c2.ready();
      await h.settle();
      await c2.close();
      await h.settle();
      h.server.add(Conn(status: 401));
      h.server.add(Conn());
      await h.timers.advance(const Duration(seconds: 2));
      expect(h.refreshCalls, 2);
      expect(h.stops, isEmpty);
      await h.client.stop();
    });
  });

  group('429', () {
    test('espera longa (≥ 30 s, Retry-After respeitado), nunca na hora', () async {
      final h = Harness(jitter: 0);
      h.server.add(Conn(status: 429, headers: {'retry-after': '10'}));
      final c2 = h.server.add(Conn());
      h.client.start();
      await h.settle();
      expect(h.server.requests, hasLength(1));
      expect(h.timers.pending.single, const Duration(seconds: 30));
      await h.timers.advance(const Duration(seconds: 29));
      expect(h.server.requests, hasLength(1));
      await h.timers.advance(const Duration(seconds: 2));
      expect(h.server.requests, hasLength(2));
      await c2.close();
      await h.client.stop();
    });

    test('429 em sequência cresce (60 s) ; Retry-After de 90 s vale 90 s', () async {
      final h = Harness(jitter: 0);
      h.server.add(Conn(status: 429, headers: {'retry-after': '90'}));
      h.server.add(Conn(status: 429, headers: {'retry-after': '10'}));
      h.client.start();
      await h.settle();
      expect(h.timers.pending.single, const Duration(seconds: 90));
      await h.timers.advance(const Duration(seconds: 90));
      expect(h.timers.pending.single, const Duration(seconds: 60));
      await h.client.stop();
    });
  });

  test('404/501 (backend sem tempo real) → PARA, sem insistir', () async {
    for (final code in [404, 501]) {
      final h = Harness();
      h.server.add(Conn(status: code));
      h.client.start();
      await h.settle();
      expect(h.stops, [RealtimeStopReason.unsupported], reason: '$code');
      expect(h.timers.pending, isEmpty);
    }
  });

  test('5xx → backoff e nova tentativa', () async {
    final h = Harness();
    h.server.add(Conn(status: 503));
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    await h.timers.advance(const Duration(seconds: 1));
    expect(h.server.requests, hasLength(2));
    expect(h.stops, isEmpty);
    await c2.close();
    await h.client.stop();
  });

  test('sem token (nenhuma sessão / sessão limitada) → NENHUMA requisição', () async {
    final h = Harness();
    h.token = null;
    h.client.start();
    await h.settle();
    expect(h.server.requests, isEmpty);
    expect(h.server.clientsCreated, 0);
    expect(h.stops, [RealtimeStopReason.noSession]);
    expect(h.client.isRunning, isFalse);
  });

  test('o provedor de token lançou (rede) → backoff, depois tenta de novo', () async {
    final h = Harness();
    h.tokenError = Exception('refresh offline');
    final c = h.server.add(Conn());
    h.client.start();
    await h.settle();
    expect(h.server.requests, isEmpty);
    h.tokenError = null;
    await h.timers.advance(const Duration(seconds: 1));
    expect(h.server.requests, hasLength(1));
    await c.close();
    await h.client.stop();
  });

  test('vigia de silêncio: sem NENHUM byte por 45 s → derruba e reconecta; '
      'o heartbeat de 15 s mantém viva', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    for (var i = 0; i < 6; i++) {
      await h.timers.advance(const Duration(seconds: 15));
      c1.heartbeat();
      await h.settle();
    }
    expect(h.server.requests, hasLength(1)); // 90 s, viva graças aos hb
    await h.timers.advance(const Duration(seconds: 46));
    expect(c1.bodyCancelled, isTrue);
    await h.timers.advance(const Duration(seconds: 2));
    expect(h.server.requests, hasLength(2));
    await c2.close();
    await h.client.stop();
  });

  test('stop(): cancela o corpo, fecha o cliente, limpa timers e não reabre',
      () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready(expiresAt: h.timers.now().millisecondsSinceEpoch ~/ 1000 + 900);
    await h.settle();
    await h.client.stop();
    expect(c1.bodyCancelled, isTrue);
    expect(h.server.clientsClosed, 1);
    expect(h.timers.pending, isEmpty);
    expect(h.client.isRunning, isFalse);
    expect(h.client.lastEventId, isNull);
    await h.timers.advance(const Duration(hours: 1));
    expect(h.server.requests, hasLength(1));
    expect(h.stops, isEmpty); // stop() pedido pelo chamador não é « parada »
  });

  test('stop() durante o envio em curso não ressuscita o laço', () async {
    final h = Harness();
    final gate = Completer<void>();
    final c1 = h.server.add(Conn(gate: gate));
    h.server.add(Conn());
    h.client.start();
    await h.settle();
    expect(h.server.requests, hasLength(1));
    await h.client.stop();
    gate.complete();
    await h.settle();
    await h.timers.advance(const Duration(minutes: 1));
    expect(h.server.requests, hasLength(1));
    expect(h.signals, isEmpty);
    unawaited(c1.close()); // nunca ouvida: close() só completa com ouvinte
  });

  test('stop() durante a espera do backoff cancela a espera', () async {
    final h = Harness();
    h.server.add(Conn(sendError: Exception('x')));
    h.server.add(Conn());
    h.client.start();
    await h.settle();
    expect(h.timers.pending, hasLength(1));
    await h.client.stop();
    expect(h.timers.pending, isEmpty);
    await h.timers.advance(const Duration(minutes: 1));
    expect(h.server.requests, hasLength(1));
  });

  test('stop() + start() (outro usuário): nada do cursor anterior vaza', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.change('Messages', 'e1.3');
    await h.settle();
    await h.client.stop();
    h.token = 'tok-outro';
    h.client.start();
    await h.settle();
    expect(h.server.requests[1].headers.containsKey('Last-Event-ID'), isFalse);
    expect(h.server.requests[1].headers['Authorization'], 'Bearer tok-outro');
    await c2.close();
    await h.client.stop();
  });

  test('reconnectNow() com a conexão aberta: reabre na hora com o token novo e '
      'o cursor', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.change('Messages', 'e1.4');
    await h.settle();
    h.token = 'tok-renovado';
    h.client.reconnectNow();
    await h.settle();
    expect(c1.bodyCancelled, isTrue);
    expect(h.server.requests, hasLength(2));
    expect(h.server.requests[1].headers['Authorization'], 'Bearer tok-renovado');
    expect(h.server.requests[1].headers['Last-Event-ID'], 'e1.4');
    await c2.close();
    await h.client.stop();
  });

  test('reconnectNow() durante a espera acorda o laço', () async {
    final h = Harness();
    h.server.add(Conn(sendError: Exception('x')));
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    expect(h.server.requests, hasLength(1));
    h.client.reconnectNow();
    await h.settle();
    expect(h.server.requests, hasLength(2));
    await c2.close();
    await h.client.stop();
  });

  test('reabertura proativa 20 s antes do exp do JWT, com o token do momento',
      () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    final exp = h.timers.now().millisecondsSinceEpoch ~/ 1000 + 900;
    c1.ready(expiresAt: exp);
    await h.settle();
    await h.run(c1, const Duration(seconds: 870));
    expect(h.server.requests, hasLength(1));
    h.token = 'tok-renovado';
    await h.run(c1, const Duration(seconds: 15));
    expect(h.server.requests, hasLength(2));
    expect(h.server.requests[1].headers['Authorization'], 'Bearer tok-renovado');
    expect(c1.bodyCancelled, isTrue);
    await c2.close();
    await h.client.stop();
  });

  test('exceção no consumidor do sinal não derruba a conexão', () async {
    final timers = FakeTimers();
    final server = FakeServer();
    var n = 0;
    final client = RealtimeSseClient(
      url: url,
      tokenProvider: () async => 't',
      onSignal: (_) {
        n++;
        throw StateError('bug do consumidor');
      },
      clientFactory: server.clientFactory,
      timerFactory: timers.create,
      now: timers.now,
      random: FixedRandom(1),
    );
    final c = server.add(Conn());
    client.start();
    await FakeTimers.settle();
    c.ready();
    c.change('Messages', 'e.1');
    c.change('Messages', 'e.2');
    await FakeTimers.settle();
    expect(n, 3);
    expect(client.isConnected, isTrue);
    expect(client.lastEventId, 'e.2');
    await client.stop();
  });

  test('erro no meio do corpo → reconecta com backoff', () async {
    final h = Harness();
    final c1 = h.server.add(Conn());
    final c2 = h.server.add(Conn());
    h.client.start();
    await h.settle();
    c1.ready();
    c1.body.addError(http.ClientException('reset'));
    await h.settle();
    await h.timers.advance(const Duration(seconds: 1));
    expect(h.server.requests, hasLength(2));
    await c2.close();
    await h.client.stop();
  });
}
