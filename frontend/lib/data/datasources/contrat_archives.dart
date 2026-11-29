import 'package:habitafrance/data/models/contrat_archive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Archives immuables de contrats finalisés (F11) — **lecture seule**.
///
/// Il n'y a volontairement aucune méthode d'écriture : la ligne est créée par un
/// trigger en base (EDL de sortie finalisé) et la table refuse UPDATE/DELETE.
/// La RLS ne renvoie que les contrats dont l'utilisateur est le locataire ou le
/// propriétaire — aucun filtre côté client n'est donc nécessaire pour la sécurité.
class ContratArchivesDatasource {
  ContratArchivesDatasource._();

  static final _db = Supabase.instance.client;
  static const _table = 'Contrat_Archives';

  /// Transforme les lignes brutes en modèles (fonction pure, testable).
  static List<ContratArchive> parseRows(Iterable<dynamic> rows) => rows
      .map((r) => ContratArchive.fromMap(Map<String, dynamic>.from(r as Map)))
      .toList();

  /// Contrats archivés visibles par l'utilisateur courant, du plus récent au
  /// plus ancien. Pas de cache : liste courte, jamais modifiée après coup.
  static Future<List<ContratArchive>> listMine() async {
    final rows = await _db
        .from(_table)
        .select()
        .order('archived_at', ascending: false);
    return parseRows(rows);
  }
}
