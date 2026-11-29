import 'package:habitafrance/data/models/candidature.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Partage du dossier (coffre) à une candidature — table `Candidature_Documents`.
///
/// - **Pas de [DataCache]** : ce sont des pièces d'identité ; chaque lecture
///   repasse par la RLS (révocation / demande ignorée = effet immédiat).
/// - Le locataire crée et **révoque** ses lignes ; le propriétaire de
///   l'immeuble ne fait que lire celles qui sont actives (la RLS filtre).
class CandidaturesDatasource {
  CandidaturesDatasource._();

  static final SupabaseClient _db = Supabase.instance.client;
  static const String _table = 'Candidature_Documents';
  static const String _select = '*, document:Documents_Locataire!document_id(*)';

  /// Partage (ou re-partage après révocation) les [documentIds] avec le
  /// propriétaire de la demande [demandeId]. Réservé au locataire de la demande.
  static Future<void> share(int demandeId, List<int> documentIds) async {
    if (documentIds.isEmpty) return;
    await _db.from(_table).upsert(
      [
        for (final id in documentIds)
          {'demande_id': demandeId, 'document_id': id, 'revoked_at': null},
      ],
      onConflict: 'demande_id,document_id',
    );
  }

  /// Consentements **actifs** d'une demande, avec leur document quand il est
  /// lisible (la RLS décide : le propriétaire ne voit que les actifs).
  static Future<List<CandidatureDocument>> listActive(int demandeId) async {
    final rows = await _db
        .from(_table)
        .select(_select)
        .eq('demande_id', demandeId)
        .isFilter('revoked_at', null)
        .order('shared_at');
    return (rows as List)
        .map((r) => CandidatureDocument.fromMap(r as Map<String, dynamic>))
        .where((c) => c.document != null)
        .toList();
  }

  /// Retire l'accès à **un** document.
  static Future<void> revoke(int candidatureDocumentId) async {
    await _db
        .from(_table)
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', candidatureDocumentId)
        .isFilter('revoked_at', null);
  }

  /// Retire tout l'accès du propriétaire pour cette demande.
  static Future<void> revokeAll(int demandeId) async {
    await _db
        .from(_table)
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('demande_id', demandeId)
        .isFilter('revoked_at', null);
  }

  /// Ce document est-il **actuellement partagé** (au moins un consentement non
  /// révoqué) avec un propriétaire ? Sert à avertir avant sa suppression : la
  /// suppression l'emporte (cascade) et retire l'accès sur-le-champ. Le
  /// locataire lit ses propres lignes (RLS) ; pas de cache (donnée personnelle).
  static Future<bool> isDocumentShared(int documentId) async {
    final rows = await _db
        .from(_table)
        .select('id')
        .eq('document_id', documentId)
        .isFilter('revoked_at', null)
        .limit(1);
    return (rows as List).isNotEmpty;
  }
}
