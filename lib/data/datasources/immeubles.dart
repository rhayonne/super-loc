import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/immeuble_delete_policy.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Suppression refusée par la règle métier ([evaluateImmeubleDelete]) : le
/// message est déjà en français et destiné à l'utilisateur.
class ImmeubleDeleteBlocked implements Exception {
  final String message;
  const ImmeubleDeleteBlocked(this.message);
  @override
  String toString() => message;
}

class ImmeublesDatasource {
  ImmeublesDatasource._();

  static final SupabaseClient _client = Supabase.instance.client;
  static const String _table = 'Immeubles';
  static const String _selectWithType =
      '*, Immeuble_Types_Reference!type_id(id, name)';

  static final _cache = DataCache.instance;

  /// Vide tout le cache des immeubles (après un write).
  static void _invalidate() => _cache.invalidatePrefix(CacheKeys.immeubles);

  /// Lista pública: apenas imóveis ativos.
  static Future<List<ImmeublesModel>> listAll({bool refresh = false}) {
    return _cache.get(
      '${CacheKeys.immeubles}all',
      () async {
        final rows = await _client
            .from(_table)
            .select(_selectWithType)
            .eq('is_active', true)
            .order('created_at', ascending: false);
        return _map(rows);
      },
      refresh: refresh,
    );
  }

  /// Lista do proprietário: todos os imóveis (ativos e inativos).
  ///
  /// **Multi-tenant**: se o usuário pertence a uma empresa (`entreprise_id`),
  /// retorna **todos os imóveis da empresa** (todos os membros veem tudo); caso
  /// contrário, apenas os imóveis cujo `owner_id` é o usuário.
  static Future<List<ImmeublesModel>> listByOwner(
    String ownerId, {
    bool refresh = false,
  }) {
    return _cache.get(
      '${CacheKeys.immeubles}owner:$ownerId',
      () async {
        final entrepriseId = await _entrepriseIdOf(ownerId);
        final query = _client.from(_table).select(_selectWithType);
        final filtered = entrepriseId != null
            ? query.eq('entreprise_id', entrepriseId)
            : query.eq('owner_id', ownerId);
        final rows = await filtered.order('created_at', ascending: false);
        return _map(rows);
      },
      refresh: refresh,
    );
  }

  /// `entreprise_id` do usuário (cache em memória). RLS permite ler a própria
  /// linha (`id = auth.uid()`), que é o caso aqui (ownerId = usuário atual).
  static final Map<String, int?> _entrepriseCache = {};
  static Future<int?> _entrepriseIdOf(String userId) async {
    if (_entrepriseCache.containsKey(userId)) return _entrepriseCache[userId];
    final row = await _client
        .from('Users_Client')
        .select('entreprise_id')
        .eq('id', userId)
        .maybeSingle();
    final id = (row?['entreprise_id'] as num?)?.toInt();
    _entrepriseCache[userId] = id;
    return id;
  }

  /// Limpa o cache de empresa (ex.: no logout).
  static void clearEntrepriseCache() => _entrepriseCache.clear();

  static Future<ImmeublesModel?> byId(int id, {bool refresh = false}) {
    return _cache.get(
      '${CacheKeys.immeubles}id:$id',
      () async {
        final row = await _client
            .from(_table)
            .select(_selectWithType)
            .eq('id', id)
            .maybeSingle();
        return row == null ? null : ImmeublesModel.fromMap(row);
      },
      refresh: refresh,
    );
  }

  static Future<ImmeublesModel> create(ImmeublesModel input) async {
    final inserted = await _client
        .from(_table)
        .insert(input.toInsert())
        .select(_selectWithType)
        .single();
    _invalidate();
    return ImmeublesModel.fromMap(inserted);
  }

  static Future<ImmeublesModel> update(ImmeublesModel input) async {
    final updated = await _client
        .from(_table)
        .update(input.toInsert())
        .eq('id', input.id)
        .select(_selectWithType)
        .single();
    _invalidate();
    return ImmeublesModel.fromMap(updated);
  }

  /// Active/désactive un immeuble (désactivé = retiré des annonces, mais
  /// l'historique — EDL, baux, recettes — est conservé). Utilisé par le
  /// parcours « Supprimer l'immeuble » quand la suppression est refusée.
  static Future<void> setActive(int id, bool active) async {
    await _client.from(_table).update({'is_active': active}).eq('id', id);
    _invalidate();
  }

  /// Compteurs servant à la règle de suppression
  /// ([evaluateImmeubleDelete]) et au texte de confirmation.
  static Future<ImmeubleDeleteCounts> deleteCounts(int id) async {
    Future<int> n(String table, {String col = 'immeuble_id'}) async {
      final rows = await _client.from(table).select('id').eq(col, id);
      return (rows as List).length;
    }

    final chambres = await _client
        .from('Chambres')
        .select('id, est_loue')
        .eq('immeuble_id', id);
    final chambresList = (chambres as List).cast<Map<String, dynamic>>();
    // Collectif interne d'un bail individuel = invisible pour l'utilisateur :
    // on ne compte que les EDL qu'il voit dans ses listes.
    final edlRows = await _client
        .from('etat_de_lieux')
        .select('partie, type_bail')
        .eq('immeuble_id', id);
    final edlCount = countEdlRows(
      (edlRows as List).cast<Map<String, dynamic>>(),
    );
    return ImmeubleDeleteCounts(
      edl: edlCount.visibles,
      edlInternes: edlCount.internes,
      recettes: await n('Recettes'),
      factures: await n('Factures'),
      demandes: await n('Demandes_Contact'),
      decomptes: await n('vetuste_decompte'),
      chambresLouees: chambresList.where((c) => c['est_loue'] == true).length,
      chambres: chambresList.length,
      pieces: await n('Pieces'),
      inventaire: await n('Inventaire'),
      lots: await n('Immeuble_Lots'),
    );
  }

  /// Supprime un immeuble **sans historique** et sa structure (inventaire →
  /// pièces → lots détachés → chambres → charges → immeuble), dans l'ordre qui
  /// respecte les clés étrangères. **Bloqué** (exception au message français,
  /// affichable tel quel) s'il existe des états des lieux/baux, recettes,
  /// factures, demandes de contact, décomptes de vétusté ou chambres louées — voir
  /// [evaluateImmeubleDelete]. Utilisé aussi à la fin du **tour guidé**
  /// (« supprimer l'immeuble d'essai »).
  static Future<void> delete(int id) async {
    final verdict = evaluateImmeubleDelete(await deleteCounts(id));
    if (!verdict.allowed) throw ImmeubleDeleteBlocked(verdict.message);

    // Inventaire (immeuble, pièces, chambres) d'abord, puis les pièces.
    await _client.from('Inventaire').delete().eq('immeuble_id', id);
    await _client.from('Pieces').delete().eq('immeuble_id', id);
    // Les lots appartiennent au catalogue du propriétaire : on les détache.
    await _client
        .from('Immeuble_Lots')
        .update({'immeuble_id': null}).eq('immeuble_id', id);
    // Chambres (vides : aucune n'est louée, vérifié plus haut).
    await _client.from('Chambres').delete().eq('immeuble_id', id);
    await _client.from('Immeuble_Charges').delete().eq('immeuble_id', id);
    await _client.from(_table).delete().eq('id', id);
    // Invalide les caches impactés.
    _cache.invalidatePrefix(CacheKeys.immeubles);
    _cache.invalidatePrefix(CacheKeys.chambres);
    _cache.invalidatePrefix(CacheKeys.pieces);
    _cache.invalidatePrefix(CacheKeys.inventaire);
    _cache.invalidatePrefix(CacheKeys.immeubleCharges);
  }

  static List<ImmeublesModel> _map(List rows) =>
      rows.map((r) => ImmeublesModel.fromMap(r as Map<String, dynamic>)).toList();
}
