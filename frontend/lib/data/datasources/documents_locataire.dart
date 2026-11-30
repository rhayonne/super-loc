import 'dart:typed_data';

import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Accès au coffre-fort de documents (`Documents_Locataire`).
///
/// - Fichiers dans le bucket **privé** `documents`, sous `coffre/<locataire>/` ;
///   en base on garde le chemin, jamais une URL (référence `doc:<path>`).
/// - **Pas de [DataCache]** : ce sont des pièces d'identité. Un cache mémoire
///   survivrait à la fin du contrat côté bailleur ; chaque lecture repasse par
///   la RLS.
/// - Le bailleur lié n'a que des lectures ([listForLocataire]) ; la RLS refuse
///   tout le reste.
class DocumentsLocataireDatasource {
  DocumentsLocataireDatasource._();

  static final SupabaseClient _db = Supabase.instance.client;
  static const String _table = 'Documents_Locataire';
  static const String _typesTable = 'Document_Types_Reference';

  /// Types de documents actifs, dans l'ordre d'affichage.
  static Future<List<DocumentTypeRef>> listTypes() async {
    final rows = await _db
        .from(_typesTable)
        .select()
        .eq('is_active', true)
        .order('ordre');
    return (rows as List)
        .map((r) => DocumentTypeRef.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  /// Documents actifs de [locataireId]. Pour le locataire : les siens ; pour un
  /// bailleur : ceux de son locataire lié, ou **rien** (la RLS filtre).
  static Future<List<DocumentLocataire>> listForLocataire(
    String locataireId,
  ) async {
    final rows = await _db
        .from(_table)
        .select()
        .eq('owner_id', locataireId)
        .eq('actif', true)
        .order('created_at');
    return (rows as List)
        .map((r) => DocumentLocataire.fromMap(r as Map<String, dynamic>))
        .toList();
  }

  /// Ajoute (ou remplace, pour les types « un seul fichier ») un document du
  /// locataire connecté. Le trigger SQL désactive l'ancien ; on le purge ensuite.
  static Future<DocumentLocataire> upload({
    required DocumentTypeRef type,
    int? garantId,
    required Uint8List bytes,
    required String filename,
  }) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw StateError('Aucun utilisateur connecté.');
    final error = DocumentRules.validate(filename: filename, size: bytes.length);
    if (error != null) throw ArgumentError(error);
    // Le contenu doit correspondre au format annoncé par l'extension.
    final mime = DocumentRules.sniffMime(bytes) ??
        (throw ArgumentError('Le contenu du fichier ne correspond pas à un PDF, JPG ou PNG.'));
    // Le chemin ÉCRIT est celui que renvoie le stockage : sur Supabase c'est
    // celui qu'on propose, sur le nouveau backend (pg) le serveur nomme le
    // fichier (`coffre/<uid>/<hex>.<ext>`). On ne stocke jamais notre devinette.
    final ref = await StorageService.uploadDocument(
      bytes: bytes,
      path: DocumentRules.pathFor(uid, mime),
      contentType: mime,
      folder: 'coffre',
    );
    final path = StorageService.pathOfRef(ref);
    try {
      final row = await _db
          .from(_table)
          .insert({
            'owner_id': uid,
            'type_code': type.code,
            'garant_id': garantId,
            'nom_fichier': DocumentRules.displayName(filename),
            'storage_path': path,
            'mime': mime,
            'taille': bytes.length,
          })
          .select()
          .single();
      await purgeReplaced();
      return DocumentLocataire.fromMap(row);
    } catch (_) {
      // Pas de fichier orphelin si la ligne n'a pas pu être créée.
      await StorageService.delete('${StorageService.docPrefix}$path')
          .catchError((_) {});
      rethrow;
    }
  }

  /// Supprime un document (ligne + fichier). Réservé au propriétaire (RLS).
  static Future<void> delete(DocumentLocataire doc) async {
    await _db.from(_table).delete().eq('id', doc.id);
    await StorageService.delete(doc.ref).catchError((_) {});
  }

  /// Supprime tous les documents (lignes + fichiers) d'un garant. Best-effort :
  /// appelé avant la suppression du garant, ne doit jamais la bloquer.
  static Future<void> deleteForGarant(int garantId) async {
    try {
      final rows = await _db.from(_table).select().eq('garant_id', garantId);
      for (final r in rows as List) {
        await delete(DocumentLocataire.fromMap(r as Map<String, dynamic>));
      }
    } catch (_) {
      // best-effort : nettoyage avant la suppression du garant, qui ne doit
      // jamais être bloquée (les lignes tombent de toute façon en cascade).
    }
  }

  /// Nettoie les fichiers remplacés (lignes `actif = false`). Best-effort.
  static Future<void> purgeReplaced() async {
    try {
      final rows = await _db.from(_table).select().eq('actif', false);
      for (final r in rows as List) {
        await delete(DocumentLocataire.fromMap(r as Map<String, dynamic>));
      }
    } catch (_) {/* sera retenté au prochain envoi */}
  }
}
