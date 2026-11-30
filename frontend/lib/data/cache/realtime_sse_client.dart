import 'dart:async';
import 'dart:math';

import 'package:habitafrance/data/cache/realtime_protocol.dart';
import 'package:habitafrance/data/cache/sse_frame_parser.dart';
import 'package:http/http.dart' as http;

/// Pourquoi le client s'est arrêté **de lui-même** (jamais pour un `stop()`
/// demandé par l'appelant).
enum RealtimeStopReason {
  /// Pas de jeton : aucune session, ou session limitée (« définir le mot de
  /// passe ») qui ne doit JAMAIS ouvrir le flux.
  noSession,

  /// 401 après un renouvellement de session (ou renouvellement impossible) :
  /// la session est morte, le flux d'auth (`signedOut`) s'en occupe.
  unauthorized,

  /// 404/501 : ce backend n'a pas de temps réel.
  unsupported,
}

typedef RealtimeTimerFactory = Timer Function(Duration d, void Function() cb);

/// Client du flux `GET /realtime/v1/stream` (SSE, `docs/infra/BACKEND_SPRING.md`
/// § 13) sur `package:http` : streaming réel sur le web (`fetch` +
/// `ReadableStream`, avec l'en-tête `Authorization` qu'`EventSource` ne sait pas
/// envoyer) comme sur mobile/desktop (`HttpClient`).
///
/// Il ne connaît ni Supabase ni le cache : il reçoit un fournisseur de jeton et
/// rend des [RealtimeSignal]s. Tout ce qui est temporel (minuteries, horloge,
/// hasard, client HTTP) est injectable, pour tester sans réseau ni attente.
///
/// Garanties :
/// - **un seul** laser de connexion à la fois ; un compteur de génération rend
///   caducs tous les rappels d'une connexion remplacée (jamais deux
///   reconnexions, jamais de résurrection après [stop]) ;
/// - un `http.Client` **neuf par connexion**, fermé après annulation de
///   l'abonnement (sur le web, fermer annule le `fetch` en cours) ;
/// - le jeton n'est écrit nulle part (ni log, ni message d'erreur) ;
/// - reconnexion à l'infini (1 s → 30 s + jitter ; 429 : 30 s → 5 min), sauf
///   `noSession` / `unauthorized` / `unsupported` ;
/// - reconnexion **immédiate** sur `bye token_expired` (flux normal toutes les
///   ~15 min) et réouverture **proactive** 20 s avant le `exp` du JWT ;
/// - veilleur de silence : sans aucun octet pendant [idleTimeout] (le serveur
///   envoie un heartbeat toutes les 15 s) la connexion est jetée — couvre les
///   connexions à moitié ouvertes et les proxys qui tamponnent.
class RealtimeSseClient {
  final Uri url;

  /// Jeton d'accès **actuel** (renouvelé si proche de l'expiration), ou `null`
  /// sans session. Peut lancer (réseau) : on retente avec le backoff.
  final Future<String?> Function() tokenProvider;

  /// Renouvelle la session après un 401 ; `null`/absent = pas de nouvel essai.
  final Future<String?> Function()? refreshToken;

  final void Function(RealtimeSignal signal) onSignal;
  final void Function(RealtimeStopReason reason)? onStopped;

  final http.Client Function() _clientFactory;
  final RealtimeTimerFactory _timer;
  final DateTime Function() _now;
  final RealtimeBackoff _backoff;

  /// Silence maximal toléré (3 heartbeats).
  final Duration idleTimeout;

  /// Délai pour obtenir les en-têtes de la réponse (jamais appliqué au corps).
  final Duration connectTimeout;

  /// Une connexion « stable » vécue au moins ça après son `ready` remet le
  /// backoff à zéro (sinon un serveur qui accepte puis coupe aussitôt serait
  /// rappelé chaque seconde).
  final Duration stableAfter;

  /// Réouverture avant le `exp` du JWT.
  final Duration reopenMargin;

  RealtimeSseClient({
    required this.url,
    required this.tokenProvider,
    required this.onSignal,
    this.refreshToken,
    this.onStopped,
    http.Client Function()? clientFactory,
    RealtimeTimerFactory? timerFactory,
    DateTime Function()? now,
    Random? random,
    this.idleTimeout = const Duration(seconds: 45),
    this.connectTimeout = const Duration(seconds: 20),
    this.stableAfter = const Duration(seconds: 5),
    this.reopenMargin = const Duration(seconds: 20),
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _timer = timerFactory ?? ((d, cb) => Timer(d, cb)),
       _now = now ?? DateTime.now,
       _backoff = RealtimeBackoff(random: random);

  int _gen = 0;
  bool _running = false;
  bool _connected = false;
  String? _lastEventId;
  bool _refreshTried = false;

  // État de la connexion courante (null hors connexion).
  http.Client? _client;
  StreamSubscription<SseFrame>? _sub;
  Completer<void>? _done;
  Timer? _idleTimer;
  Timer? _expiryTimer;
  bool _reopenRequested = false;

  // Attente (backoff) en cours.
  Completer<void>? _sleeping;
  Timer? _sleepTimer;

  bool get isRunning => _running;

  /// Connexion ouverte et `ready` reçu.
  bool get isConnected => _connected;

  /// Curseur du dernier `change` vu (`Last-Event-ID` à la reconnexion).
  String? get lastEventId => _lastEventId;

  void start() {
    if (_running) return;
    _running = true;
    _lastEventId = null;
    _refreshTried = false;
    _backoff.reset();
    final gen = ++_gen;
    unawaited(_loop(gen));
  }

  /// Ferme le flux et libère tout (minuteries, client, abonnement). Remet le
  /// curseur à zéro : le prochain `start()` peut être celui d'un autre compte.
  Future<void> stop() async {
    _gen++;
    _running = false;
    _teardown();
    _wake();
    _lastEventId = null;
    _backoff.reset();
  }

  /// Rouvre maintenant avec le jeton actuel (jeton renouvelé) : coupe la
  /// connexion ouverte ou réveille l'attente du backoff. Le curseur est gardé.
  void reconnectNow() {
    if (!_running) return;
    _reopenRequested = true;
    final d = _done;
    if (d != null && !d.isCompleted) d.complete();
    _wake();
  }

  // ── boucle ────────────────────────────────────────────────────────────────

  bool _alive(int gen) => _running && gen == _gen;

  Future<void> _loop(int gen) async {
    while (_alive(gen)) {
      final outcome = await _guarded(gen);
      if (!_alive(gen)) return;
      final stop = outcome.stop;
      if (stop != null) {
        _running = false;
        _gen++;
        _teardown();
        _wake();
        onStopped?.call(stop);
        return;
      }
      await _sleep(outcome.delay);
    }
  }

  /// [_connectOnce] dans une zone gardée : une erreur non capturée née dans
  /// `package:http` (ex. `AbortError` du navigateur quand on ferme le client,
  /// hors de toute chaîne `await`) ne remonte pas en console ; elle coupe
  /// seulement la connexion courante.
  Future<_Outcome> _guarded(int gen) {
    final c = Completer<_Outcome>();
    runZonedGuarded(
      () async {
        try {
          final o = await _connectOnce(gen);
          if (!c.isCompleted) c.complete(o);
        } catch (_) {
          if (!c.isCompleted) c.complete(_Outcome.retry(_backoff.next()));
        }
      },
      (error, stack) {
        final d = _done;
        if (d != null && !d.isCompleted) d.complete();
      },
    );
    return c.future;
  }

  Future<void> _sleep(Duration d) {
    if (d <= Duration.zero) return Future<void>.value();
    final c = Completer<void>();
    _sleeping = c;
    _sleepTimer = _timer(d, () {
      if (!c.isCompleted) c.complete();
    });
    return c.future.whenComplete(() {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      _sleeping = null;
    });
  }

  void _wake() {
    final s = _sleeping;
    if (s != null && !s.isCompleted) s.complete();
  }

  void _teardown() {
    _connected = false;
    _idleTimer?.cancel();
    _idleTimer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final d = _done;
    if (d != null && !d.isCompleted) d.complete();
    _done = null;
    final sub = _sub;
    _sub = null;
    // Annuler l'abonnement AVANT de fermer le client (sur le web, `close()`
    // avorte le `fetch` : l'abonnement ne doit plus écouter).
    if (sub != null) unawaited(sub.cancel().catchError((_) {}));
    final client = _client;
    _client = null;
    client?.close();
  }

  // ── une connexion ─────────────────────────────────────────────────────────

  Future<_Outcome> _connectOnce(int gen) async {
    final String? token;
    try {
      token = await tokenProvider();
    } catch (_) {
      return _Outcome.retry(_backoff.next()); // réseau pendant le refresh
    }
    if (!_alive(gen)) return _Outcome.retry(Duration.zero);
    if (token == null || token.isEmpty) {
      return _Outcome.halt(RealtimeStopReason.noSession);
    }

    final client = _clientFactory();
    _client = client;
    _reopenRequested = false;

    final request = http.Request('GET', url)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'text/event-stream';
    final cursor = _lastEventId;
    if (cursor != null) request.headers['Last-Event-ID'] = cursor;

    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(connectTimeout);
    } catch (_) {
      if (_alive(gen)) _closeClient(client);
      return _Outcome.retry(_backoff.next());
    }
    if (!_alive(gen)) {
      _closeClient(client);
      return _Outcome.retry(Duration.zero);
    }

    final status = response.statusCode;
    if (status != 200) {
      final retryAfter = parseRetryAfter(response.headers['retry-after']);
      _closeClient(client);
      switch (status) {
        case 401:
          final refresh = refreshToken;
          if (refresh == null || _refreshTried) {
            return _Outcome.halt(RealtimeStopReason.unauthorized);
          }
          _refreshTried = true;
          String? renewed;
          try {
            renewed = await refresh();
          } catch (_) {
            renewed = null;
          }
          if (renewed == null) {
            return _Outcome.halt(RealtimeStopReason.unauthorized);
          }
          return _Outcome.retry(Duration.zero);
        case 429:
          return _Outcome.retry(
            _backoff.nextRateLimited(retryAfterSeconds: retryAfter),
          );
        case 404 || 501:
          return _Outcome.halt(RealtimeStopReason.unsupported);
        default:
          return _Outcome.retry(_backoff.next());
      }
    }

    // ── 200 : le flux. ──
    final done = Completer<void>();
    _done = done;
    String? byeReason;
    DateTime? readyAt;

    void touch() {
      _idleTimer?.cancel();
      _idleTimer = _timer(idleTimeout, () {
        if (!done.isCompleted) done.complete();
      });
    }

    touch();
    _sub = parseSse(
      response.stream.map((chunk) {
        touch();
        return chunk;
      }),
    ).listen(
      (frame) {
        if (!_alive(gen)) return;
        final signal = parseSignal(frame);
        if (signal == null) return;
        switch (signal) {
          case RealtimeReady(:final expiresAt):
            _connected = true;
            readyAt = _now();
            _refreshTried = false;
            _scheduleReopen(gen, expiresAt);
          case RealtimeChange(:final eventId):
            if (eventId != null) _lastEventId = eventId;
          case RealtimeResync():
            _lastEventId = null; // o cursor ne vaut plus rien
          case RealtimeBye(:final reason):
            byeReason = reason;
        }
        try {
          onSignal(signal);
        } catch (_) {
          // Un bug du consommateur ne doit pas couper le flux.
        }
      },
      onError: (Object _) {
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );

    await done.future;
    final reopen = _reopenRequested;
    final stable =
        readyAt != null && _now().difference(readyAt!) >= stableAfter;
    final alive = _alive(gen);
    if (alive) _teardown();
    if (!alive) return _Outcome.retry(Duration.zero);

    if (stable) _backoff.reset();
    if (reopen || byeReason == 'token_expired') {
      return _Outcome.retry(Duration.zero);
    }
    return _Outcome.retry(_backoff.next());
  }

  void _scheduleReopen(int gen, DateTime? expiresAt) {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (expiresAt == null) return;
    final wait = expiresAt.difference(_now()) - reopenMargin;
    if (wait <= Duration.zero) return; // jeton quasi mort : le serveur fermera
    _expiryTimer = _timer(wait, () {
      if (_alive(gen)) reconnectNow();
    });
  }

  void _closeClient(http.Client client) {
    if (identical(_client, client)) _client = null;
    client.close();
  }
}

class _Outcome {
  final Duration delay;
  final RealtimeStopReason? stop;
  const _Outcome.retry(this.delay) : stop = null;
  const _Outcome.halt(RealtimeStopReason reason)
    : delay = Duration.zero,
      stop = reason;
}
