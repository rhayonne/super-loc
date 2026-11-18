import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/models/notification_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Notifications in-app (propriétaire, locataire, super admin). Lecture/maj/
/// suppression : policies RLS `recipient_id = auth.uid()` uniquement ; la création est faite côté locataire via la RPC `notify_edl_proprietaire`
/// (SECURITY DEFINER), qui dérive le destinataire du proprietaire de l'EDL.
class NotificationsDatasource {
  NotificationsDatasource._();

  static final _db = Supabase.instance.client;
  static const _table = 'Notifications';

  static final _cache = DataCache.instance;
  static void _invalidate() => _cache.invalidatePrefix(CacheKeys.notifications);

  /// Alias historique de [listForRecipient] (conservé pour les appelants
  /// existants). Depuis la migration `notifications_destinataire_uniquement`
  /// (W0-1), la RLS ne laisse lire QUE les notifications dont on est
  /// `recipient_id` — super admin compris — et la requête filtre aussi
  /// explicitement dessus. Ne plus y voir une lecture « par propriétaire ».
  static Future<List<NotificationModel>> listByOwner({
    int limit = 50,
    bool refresh = false,
  }) => listForRecipient(limit: limit, refresh: refresh);

  /// Notifications **dont je suis le destinataire**, explicitement filtrées sur
  /// `recipient_id` (en plus de la RLS `recipient_*_notifications`, qui est la
  /// seule policy restante sur la table). Valable pour tous les profils.
  static Future<List<NotificationModel>> listForRecipient({
    int limit = 50,
    bool refresh = false,
  }) {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return Future.value(const []);
    return _cache.get(
      '${CacheKeys.notifications}recipient:$uid:$limit',
      () async {
        final rows = await _db
            .from(_table)
            .select()
            .eq('recipient_id', uid)
            .order('created_at', ascending: false)
            .limit(limit);
        return rows.map(NotificationModel.fromMap).toList();
      },
      refresh: refresh,
    );
  }

  static Future<int> unreadCount() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return 0;
    final rows = await _db
        .from(_table)
        .select('id')
        .eq('recipient_id', uid)
        .eq('is_read', false);
    return (rows as List).length;
  }

  static Future<void> markRead(int id) async {
    await _db.from(_table).update({'is_read': true}).eq('id', id);
    _invalidate();
  }

  static Future<void> markAllRead() async {
    await _db.from(_table).update({'is_read': true}).eq('is_read', false);
    _invalidate();
  }

  /// Marque comme lues les notifications liées à un EDL (rappels « à signer »,
  /// « garant requis », etc.) dès que le document est signé — quel que soit le
  /// profil. Les policies RLS (`recipient_id = auth.uid()`) restreignent la mise
  /// à jour aux notifications du destinataire courant : chaque partie efface
  /// donc ses propres avis en signant. [types] optionnel = ne cible que ces
  /// types (sinon toutes les notifications de l'EDL). Best-effort : ne bloque
  /// jamais le flux de signature.
  static Future<void> markReadForEdl(int edlId, {List<String>? types}) async {
    try {
      var q = _db
          .from(_table)
          .update({'is_read': true})
          .eq('etat_de_lieux_id', edlId)
          .eq('is_read', false);
      if (types != null && types.isNotEmpty) {
        q = q.inFilter('type', types);
      }
      await q;
      _invalidate();
    } catch (_) {
      // best-effort : la signature est déjà enregistrée
    }
  }

  /// Crée une notification pour le propriétaire de l'EDL (appelé côté locataire).
  /// Best-effort : ne doit pas bloquer le flux d'acceptation.
  static Future<void> notifyEdlProprietaire({
    required int edlId,
    required String type,
    required String title,
    String? body,
  }) async {
    try {
      await _db.rpc(
        'notify_edl_proprietaire',
        params: {
          'p_edl_id': edlId,
          'p_type': type,
          'p_title': title,
          'p_body': body,
        },
      );
    } catch (_) {
      // best-effort
    }
  }

  /// Crée une notification pour **le(s) locataire(s)** de l'EDL (appelé côté
  /// propriétaire, ex. à la finalisation). Le destinataire est dérivé de l'EDL
  /// par la RPC `notify_edl_locataire` (SECURITY DEFINER) — non falsifiable.
  /// Best-effort : ne doit pas bloquer le flux appelant.
  static Future<void> notifyEdlLocataire({
    required int edlId,
    required String type,
    required String title,
    String? body,
  }) async {
    try {
      await _db.rpc(
        'notify_edl_locataire',
        params: {
          'p_edl_id': edlId,
          'p_type': type,
          'p_title': title,
          'p_body': body,
        },
      );
    } catch (_) {
      // best-effort
    }
  }
}
