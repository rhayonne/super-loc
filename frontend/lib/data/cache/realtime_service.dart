import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_protocol.dart';
import 'package:habitafrance/data/cache/realtime_sse_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Comment le Realtime est servi sur une cible.
enum RealtimeTransport {
  /// Supabase Realtime (WebSocket, publication `supabase_realtime`) :
  /// cibles `local` / `online` / `cloud`.
  supabase,

  /// Flux SSE `GET /realtime/v1/stream` du nouveau backend (E9a) : cible `pg`.
  sse,
}

/// Écoute les changements (Postgres) sur les tables suivies et invalide le
/// cache correspondant. Expose aussi un compteur de révision par entité, pour
/// que l'UI sache « il y a du nouveau » et se rafraîchisse.
///
/// Deux transports, **même comportement observable** (invalider le préfixe de
/// cache de l'entité + incrémenter les révisions) :
/// - cibles Supabase : canaux `postgres_changes` (inchangé) ;
/// - cible `pg` : flux SSE du backend Java, via [RealtimeSseClient]
///   (`docs/infra/BACKEND_SPRING.md` § 13). Le flux ne porte aucune donnée :
///   le contenu est relu par PostgREST **sous RLS**, comme avant.
///
/// Cycle de vie : `start()` après login, `stop()` au logout.
///
/// Mapping table → préfixe de cache invalidé (voir [CacheKeys]).
class RealtimeService {
  RealtimeService._() : _sseFactory = null;

  /// Pour les tests (et le contrat réel) : flux SSE fourni par [connect],
  /// disponibilité forcée, aucun accès à `Supabase.instance`.
  @visibleForTesting
  RealtimeService.custom({
    required RealtimeSseClient Function(
      void Function(RealtimeSignal) onSignal,
      void Function(RealtimeStopReason) onStopped,
    )
    connect,
  }) : _sseFactory = connect;

  static RealtimeService _instance = RealtimeService._();
  static RealtimeService get instance => _instance;

  @visibleForTesting
  static set debugInstance(RealtimeService? s) =>
      _instance = s ?? RealtimeService._();

  final RealtimeSseClient Function(
    void Function(RealtimeSignal),
    void Function(RealtimeStopReason),
  )?
  _sseFactory;

  // Paresseux : le singleton existe sans Supabase initialisé (tests, SSE).
  SupabaseClient get _client => Supabase.instance.client;
  final _channels = <RealtimeChannel>[];
  RealtimeSseClient? _sse;
  StreamSubscription<AuthState>? _authSub;

  /// Révision globale (incrémentée à chaque événement reçu). Les pages peuvent
  /// écouter ce notifier pour se rafraîchir.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Révision par entité (clé = préfixe sans « : », ex. `immeubles`).
  final Map<String, ValueNotifier<int>> _byEntity = {};

  bool _started = false;

  /// Interrupteur global. **Réactivé** : la publication `supabase_realtime` a été
  /// réduite à 3 tables légères ([_tables] : Notifications + Demandes_Contact +
  /// Messages),
  /// aux RLS simples et indexées, donc `realtime.list_changes` redevient rapide
  /// (plus de gel côté web). Les tables aux RLS coûteuses (etat_de_lieux via
  /// `is_edl_preneur`, Pieces, Inventaire) **ne sont plus publiées** ; le signal
  /// cross-user pour les EDL passe désormais par une **Notification** (table
  /// publiée). Les autres entités s'appuient sur le cache + rechargement à
  /// l'action/navigation.
  static bool enabled = true;

  /// Tables suivies (DOIVENT correspondre à la publication `supabase_realtime`
  /// côté Supabase **et** aux tables à trigger `zz_app_rt_emit` côté `pg`).
  /// On garde seulement le cross-user léger : Notifications + Demandes_Contact
  /// + Messages (le chat, dont la RLS SELECT est volontairement triviale et
  /// indexée : `auth.uid() IN (sender_id, recipient_id)` — voir la migration
  /// `messages_demande_contact`).
  static const Map<String, String> _tables = {
    'Demandes_Contact': CacheKeys.demandes,
    'Notifications': CacheKeys.notifications,
    'Messages': CacheKeys.messages,
  };

  @visibleForTesting
  static Map<String, String> get supabaseTables => _tables;

  ValueNotifier<int> entityRevision(String entity) =>
      _byEntity.putIfAbsent(entity, () => ValueNotifier<int>(0));

  /// Transport d'une cible : SSE sur `pg`, Supabase Realtime ailleurs.
  static RealtimeTransport transportFor(DbTarget target) =>
      target == DbTarget.pg ? RealtimeTransport.sse : RealtimeTransport.supabase;

  /// URL du flux SSE d'un gateway ([baseUrl] avec ou sans « / » final).
  static Uri streamUrlFor(String baseUrl) => Uri.parse(
    '${baseUrl.trim().replaceAll(RegExp(r'/+$'), '')}/realtime/v1/stream',
  );

  /// Le Realtime existe-t-il ET est-il activé ? (Vrai sur toutes les cibles
  /// depuis la E9b ; [enabled] reste l'interrupteur de secours.)
  static bool get available => enabled && EnvConfig.realtimeAvailable;

  void start() {
    if (_started) return;
    if (_sseFactory == null && !available) return; // désactivé (voir [enabled])
    _started = true;
    if (_sseFactory != null ||
        transportFor(EnvConfig.dbTarget) == RealtimeTransport.sse) {
      _startSse();
    } else {
      _startSupabase();
    }
  }

  // ── Supabase Realtime (cibles local / online / cloud) — inchangé ─────────

  void _startSupabase() {
    for (final entry in _tables.entries) {
      final table = entry.key;
      final prefix = entry.value;
      final channel = _client
          .channel('rt:$table')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            callback: (payload) => _onChange(prefix),
          )
          .subscribe();
      _channels.add(channel);
    }
  }

  // ── Flux SSE (cible pg) ───────────────────────────────────────────────────

  void _startSse() {
    final factory = _sseFactory ?? _defaultSse;
    final client = factory(_onSignal, _onSseStopped);
    _sse = client;
    if (_sseFactory == null) {
      // Jeton renouvelé : on rouvre avec le nouveau (le curseur est gardé, le
      // serveur rejoue ce qui manque) au lieu d'attendre le `bye` du serveur.
      _authSub = _client.auth.onAuthStateChange.listen((s) {
        if (s.event == AuthChangeEvent.tokenRefreshed) onTokenRefreshed();
      });
    }
    client.start();
  }

  RealtimeSseClient _defaultSse(
    void Function(RealtimeSignal) onSignal,
    void Function(RealtimeStopReason) onStopped,
  ) => RealtimeSseClient(
    url: streamUrlFor(EnvConfig.supabaseUrl),
    tokenProvider: _sessionToken,
    refreshToken: _refreshedToken,
    onSignal: onSignal,
    onStopped: onStopped,
  );

  /// Jeton d'accès de la session **normale** courante, renouvelé s'il expire
  /// dans moins de 30 s. `null` sans session — et la session **limitée**
  /// (« définir le mot de passe ») n'est jamais adoptée par le client gotrue
  /// (`PgAuthFlow` la garde en mémoire) : elle ne peut donc pas ouvrir le flux.
  /// Une coupure réseau pendant le renouvellement **lève** (le client SSE
  /// retente avec son backoff) ; toute autre erreur d'auth → `null` (le flux
  /// `onAuthStateChange` a déjà signalé la session morte).
  static Future<String?> _sessionToken() async {
    final auth = Supabase.instance.client.auth;
    var s = auth.currentSession;
    if (s == null) return null;
    final exp = s.expiresAt;
    if (exp != null &&
        exp * 1000 - DateTime.now().millisecondsSinceEpoch < 30000) {
      try {
        s = (await auth.refreshSession()).session;
      } on AuthRetryableFetchException {
        rethrow;
      } on AuthException {
        return null;
      }
    }
    return s?.accessToken;
  }

  static Future<String?> _refreshedToken() async {
    try {
      return (await Supabase.instance.client.auth.refreshSession())
          .session
          ?.accessToken;
    } catch (_) {
      return null;
    }
  }

  /// Le jeton vient d'être renouvelé : rouvre le flux avec le nouveau.
  @visibleForTesting
  void onTokenRefreshed() => _sse?.reconnectNow();

  void _onSseStopped(RealtimeStopReason reason) {
    // Le client s'est arrêté seul (pas de session / 401 / backend sans temps
    // réel). On revient à « parado » : un prochain `start()` (nouveau login)
    // retentera. Le `signedOut` / la page « session expirée » restent l'affaire
    // du flux d'authentification.
    _started = false;
    _sse = null;
    unawaited(_authSub?.cancel());
    _authSub = null;
  }

  void _onSignal(RealtimeSignal signal) =>
      _invalidate(prefixesToInvalidate(signal, _tables));

  // ── Invalidation commune aux deux transports ─────────────────────────────

  void _onChange(String prefix) => _invalidate({prefix});

  /// Invalide les [prefixes] et incrémente les révisions : **une** fois la
  /// révision globale (une page qui écoute plusieurs entités ne recharge pas
  /// N fois) et une fois chaque entité touchée.
  void _invalidate(Set<String> prefixes) {
    if (prefixes.isEmpty) return;
    for (final p in prefixes) {
      DataCache.instance.invalidatePrefix(p);
    }
    revision.value++;
    for (final p in prefixes) {
      entityRevision(p.replaceAll(':', '')).value++;
    }
  }

  Future<void> stop() async {
    _started = false;
    for (final c in _channels) {
      await _client.removeChannel(c);
    }
    _channels.clear();
    final sse = _sse;
    _sse = null;
    await _authSub?.cancel();
    _authSub = null;
    await sse?.stop();
    DataCache.instance.clear();
  }
}

/// Préfixes de clés de cache (une source de vérité pour datasources + realtime).
class CacheKeys {
  CacheKeys._();
  static const immeubles = 'immeubles:';
  static const chambres = 'chambres:';
  static const pieces = 'pieces:';
  static const inventaire = 'inventaire:';
  static const factures = 'factures:';
  static const fournisseurs = 'fournisseurs:';
  static const demandes = 'demandes:';
  static const messages = 'messages:';
  static const edl = 'edl:';
  static const notifications = 'notifications:';
  static const visites = 'visites:';
  static const recettes = 'recettes:';
  static const garants = 'garants:';
  static const chambreCharges = 'chambre_charges:';
  static const immeubleCharges = 'immeuble_charges:';
  static const immeubleLots = 'immeuble_lots:';
  static const themes = 'themes:';
  static const chargesRef = 'charges_ref:';
  static const paymentTypes = 'payment_types:';
  static const meubleCategories = 'meuble_categories:';
  static const vetuste = 'vetuste:';
}
