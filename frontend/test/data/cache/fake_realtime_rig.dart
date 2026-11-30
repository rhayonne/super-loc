import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Hasard fixe (`nextDouble()` = [v]) — jitter déterministe dans les tests.
class FixedRandom implements Random {
  final double v;
  FixedRandom(this.v);
  @override
  double nextDouble() => v;
  @override
  bool nextBool() => v >= .5;
  @override
  int nextInt(int max) => (v * max).floor();
}

/// Un `Timer` factice piloté par [FakeTimers].
class FakeTimer implements Timer {
  final Duration due;
  final void Function() cb;
  bool _active = true;
  FakeTimer(this.due, this.cb);
  @override
  void cancel() => _active = false;
  @override
  bool get isActive => _active;
  @override
  int get tick => 0;
}

/// Horloge + minuteries fausses : le temps ne passe que par [advance].
class FakeTimers {
  Duration elapsed = Duration.zero;
  final _timers = <FakeTimer>[];
  final DateTime start = DateTime.utc(2026, 11, 30, 12);

  DateTime now() => start.add(elapsed);

  Timer create(Duration d, void Function() cb) {
    final t = FakeTimer(elapsed + d, cb);
    _timers.add(t);
    return t;
  }

  /// Durées (à partir de maintenant) des minuteries encore actives.
  List<Duration> get pending => [
    for (final t in _timers)
      if (t.isActive) t.due - elapsed,
  ]..sort();

  /// Laisse passer les microtâches / événements en attente.
  static Future<void> settle() async {
    for (var i = 0; i < 25; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> advance(Duration d) async {
    final target = elapsed + d;
    while (true) {
      FakeTimer? next;
      for (final t in _timers) {
        if (t.isActive && t.due <= target && (next == null || t.due < next.due)) {
          next = t;
        }
      }
      if (next == null) break;
      elapsed = next.due;
      next._active = false;
      next.cb();
      await settle();
    }
    elapsed = target;
    await settle();
  }
}

/// Une connexion scriptée : statut, en-têtes et un corps que le test alimente.
class Conn {
  final int status;
  final Map<String, String> headers;
  final Object? sendError;
  final Completer<void>? gate; // retient la réponse jusqu'au test
  late final StreamController<List<int>> body;
  bool bodyCancelled = false;

  Conn({
    this.status = 200,
    this.headers = const {},
    this.sendError,
    this.gate,
  }) {
    body = StreamController<List<int>>(onCancel: () => bodyCancelled = true);
  }

  void frame(String text) => body.add(utf8.encode(text));
  void ready({bool resumed = false, int? expiresAt}) => frame(
    'retry: 3000\nevent: ready\ndata: {"resumed":$resumed,'
    '"heartbeat_seconds":15${expiresAt == null ? '' : ',"expires_at":$expiresAt'}}\n\n',
  );
  void change(String table, String id, {int row = 1, String op = 'INSERT'}) =>
      frame('id: $id\nevent: change\ndata: {"table":"$table","op":"$op","id":$row}\n\n');
  void resync([String reason = 'overflow']) =>
      frame('event: resync\ndata: {"reason":"$reason"}\n\n');
  void bye(String reason) =>
      frame('event: bye\ndata: {"reason":"$reason"}\n\n');
  void heartbeat() => frame(': hb\n\n');
  Future<void> close() => body.close();
}

/// Faux serveur : file de [Conn] servies dans l'ordre, requêtes enregistrées.
class FakeServer {
  final queue = <Conn>[];
  final requests = <http.BaseRequest>[];
  int clientsCreated = 0;
  int clientsClosed = 0;

  http.Client Function() get clientFactory => () {
    clientsCreated++;
    return _TrackedClient(
      MockClient.streaming((req, _) async {
        requests.add(req);
        if (queue.isEmpty) throw http.ClientException('plus de réponse scriptée');
        final c = queue.removeAt(0);
        if (c.gate != null) await c.gate!.future;
        if (c.sendError != null) throw c.sendError!;
        return http.StreamedResponse(
          c.body.stream,
          c.status,
          headers: c.headers,
          request: req,
        );
      }),
      () => clientsClosed++,
    );
  };

  Conn add(Conn c) {
    queue.add(c);
    return c;
  }
}

class _TrackedClient extends http.BaseClient {
  final http.Client _inner;
  final void Function() onClose;
  _TrackedClient(this._inner, this.onClose);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);
  @override
  void close() {
    onClose();
    _inner.close();
  }
}
