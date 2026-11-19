import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/datasources/edl_details.dart';
import 'package:habitafrance/data/datasources/observations_edl.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/edl_historique_logic.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provenance d'une pièce/chambre rechargée (ligne `etat_de_lieux_historique`).
class HistoriqueEntry {
  final int id;
  final int etatDesLieuxId;
  final int? pieceId;
  final int? chambreId;
  final int? sourceEdlId;
  final DateTime? sourceDate;
  final HistoriqueStatut statut;
  final List<int> copiedObsIds;

  const HistoriqueEntry({
    required this.id,
    required this.etatDesLieuxId,
    this.pieceId,
    this.chambreId,
    this.sourceEdlId,
    this.sourceDate,
    this.statut = HistoriqueStatut.repris,
    this.copiedObsIds = const [],
  });

  factory HistoriqueEntry.fromMap(Map<String, dynamic> m) => HistoriqueEntry(
    id: (m['id'] as num).toInt(),
    etatDesLieuxId: (m['etat_de_lieux_id'] as num).toInt(),
    pieceId: (m['piece_id'] as num?)?.toInt(),
    chambreId: (m['chambre_id'] as num?)?.toInt(),
    sourceEdlId: (m['source_edl_id'] as num?)?.toInt(),
    sourceDate: m['source_date'] != null
        ? DateTime.parse(m['source_date'] as String)
        : null,
    statut: HistoriqueStatut.parse(m['statut'] as String?),
    copiedObsIds: ((m['copied_obs_ids'] as List?) ?? const [])
        .map((e) => (e as num).toInt())
        .toList(),
  );

  String get key => pieceId != null ? 'p:$pieceId' : 'c:$chambreId';
}

/// « Dernier état connu » par pièce/chambre (F4). Lit les EDL finalisés
/// ANTÉRIEURS (jamais modifiés) et écrit uniquement dans l'EDL cible.
class EdlHistoriqueDatasource {
  EdlHistoriqueDatasource._();

  static final _db = Supabase.instance.client;
  static const _table = 'etat_de_lieux_historique';

  static Future<List<HistoriqueCandidate>> candidates(
    int immeubleId, {
    int? excludeEdlId,
  }) async {
    final rows = await _db.rpc(
      'edl_candidats_historique',
      params: {'p_immeuble_id': immeubleId, 'p_exclude_edl': excludeEdlId},
    );
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(HistoriqueCandidate.fromMap)
        .toList();
  }

  /// Provenance de toutes les pièces/chambres d'un EDL, par clé (`p:id`/`c:id`).
  static Future<Map<String, HistoriqueEntry>> listForEdl(
    int edlId, {
    bool refresh = false,
  }) {
    // Cache sous `edl:` : invalidé par tout write EDL (et par [apply]/[reset]).
    return DataCache.instance.get('${CacheKeys.edl}historique:$edlId', () async {
      final rows = await _db
          .from(_table)
          .select()
          .eq('etat_de_lieux_id', edlId);
      return {
        for (final r in rows)
          HistoriqueEntry.fromMap(r).key: HistoriqueEntry.fromMap(r),
      };
    }, refresh: refresh);
  }

  /// Charge, pour chaque cible sans historique ni contenu, le dernier état
  /// connu. Idempotent. Best-effort par cible (une erreur n'arrête pas les
  /// autres). Retourne les cibles effectivement rechargées.
  ///
  /// [seedSection] : true → crée aussi la section (lignes avec état) ; false
  /// (bail location non meublé : pas d'inventaire) → observations seulement.
  static Future<List<HistoriqueTarget>> apply({
    required int targetEdlId,
    required int immeubleId,
    required List<HistoriqueTarget> targets,
    bool seedSection = true,
  }) async {
    final done = <HistoriqueTarget>[];
    try {
      final cands = await candidates(immeubleId, excludeEdlId: targetEdlId);
      if (cands.isEmpty) return done;
      final picks = pickSources(targets, cands, excludeEdlId: targetEdlId);
      if (picks.isEmpty) return done;

      final tracked = await listForEdl(targetEdlId, refresh: true);
      final tgtSections = await EdlDetailsDatasource.listSections(targetEdlId);
      final tgtObs = await ObservationsEdlDatasource.listByEdl(targetEdlId);
      var ordre = tgtSections.length;
      final srcSecCache = <int, List<EdlSection>>{};

      for (final t in targets) {
        final cand = picks[t.key];
        if (cand == null || tracked.containsKey(t.key)) continue;
        final hasSection = tgtSections.any(
          (s) => HistoriqueCandidate.sectionMatches(t, s.nom),
        );
        final hasObs = observationsFor(t, tgtObs).isNotEmpty;
        if (hasSection || hasObs) continue; // contenu déjà présent : on n'écrase rien
        try {
          final copiedIds = <int>[];
          if (seedSection) {
            final secs = srcSecCache[cand.edlId] ??=
                await EdlDetailsDatasource.listSections(cand.edlId);
            final srcSec = secs
                .where((s) => HistoriqueCandidate.sectionMatches(t, s.nom))
                .firstOrNull;
            if (srcSec != null) {
              final copy = buildCopiedSection(
                srcSec,
                targetEdlId: targetEdlId,
                nom: t.sectionNom,
                ordre: ordre++,
              );
              await EdlDetailsDatasource.createSectionWithLignes(
                copy,
                copy.lignes,
              );
            }
          }
          final srcObsAll = await ObservationsEdlDatasource.listByEdl(
            cand.edlId,
          );
          for (final o in observationsFor(
            t,
            srcObsAll,
            sourceEdlChambreId: cand.chambreId,
          )) {
            if (!o.hasContent) continue;
            final photos = await _copyPhotos(o.photos, targetEdlId);
            if (!o.hasContent) continue;
            final created = await ObservationsEdlDatasource.insertWall(
              buildCopiedObservation(
                o,
                targetEdlId: targetEdlId,
                photos: photos,
              ),
            );
            if (created.id != null) copiedIds.add(created.id!);
          }
          await _db.from(_table).insert({
            'etat_de_lieux_id': targetEdlId,
            if (t.kind == HistoriqueKind.piece) 'piece_id': t.id,
            if (t.kind == HistoriqueKind.chambre) 'chambre_id': t.id,
            'source_edl_id': cand.edlId,
            'source_date': cand.dateEtatLieux.toIso8601String().substring(
              0,
              10,
            ),
            'statut': 'repris',
            'copied_obs_ids': copiedIds,
          });
          done.add(t);
        } catch (_) {
          // best-effort par cible
        }
      }
    } catch (_) {
      // best-effort : l'EDL reste utilisable (auto-seed vierge ensuite)
    } finally {
      DataCache.instance.invalidatePrefix(CacheKeys.edl);
    }
    return done;
  }

  /// Copie les photos dans l'espace de l'EDL CIBLE (chemin
  /// `etat_de_lieux/{cible}/…`) : la RLS du Storage se base sur cet id, et un
  /// futur « supprimer la photo » ne doit jamais toucher un fichier de l'EDL
  /// source. Une photo non copiable est ignorée (jamais de référence partagée).
  static Future<List<String>> _copyPhotos(
    List<String> photos,
    int targetEdlId,
  ) async {
    final out = <String>[];
    for (final ref in photos) {
      try {
        final bytes = await StorageService.downloadBytes(ref);
        if (bytes == null) continue;
        out.add(
          await StorageService.upload(
            bytes: bytes,
            filename: 'historique.jpg',
            folder: 'etat_de_lieux/$targetEdlId/historique',
          ),
        );
      } catch (_) {
        // best-effort : une photo non recopiable est ignorée, la reprise du
        // reste de la pièce (lignes, observations) continue.
      }
    }
    return out;
  }

  /// « Inchangée » : le propriétaire confirme en 1 clic l'état repris.
  static Future<void> markInchange(int entryId) async {
    await _db
        .from(_table)
        .update({
          'statut': 'inchange',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', entryId);
    DataCache.instance.invalidatePrefix('${CacheKeys.edl}historique:');
  }

  /// « Réinitialiser (vierge) » : efface l'état repris DANS L'EDL CIBLE
  /// uniquement (état/fonctionnement/commentaires des lignes, observations
  /// copiées et leurs photos copiées). La structure (équipements) reste. L'EDL
  /// source n'est jamais touché.
  static Future<void> reset(HistoriqueEntry e, HistoriqueTarget t) async {
    final secs = await EdlDetailsDatasource.listSections(e.etatDesLieuxId);
    for (final s in secs.where(
      (s) => HistoriqueCandidate.sectionMatches(t, s.nom),
    )) {
      // Valeurs nulles EXPLICITES (les `toInsert()` des modèles omettent les null).
      await _db
          .from('etat_de_lieux_sections')
          .update({'commentaire_global': null})
          .eq('id', s.id!);
      await _db
          .from('etat_de_lieux_lignes')
          .update({
            'etat_usure': null,
            'fonctionnement': null,
            'commentaires': null,
          })
          .eq('section_id', s.id!);
    }
    final obs = await ObservationsEdlDatasource.listByEdl(e.etatDesLieuxId);
    for (final o in obs.where((o) => e.copiedObsIds.contains(o.id))) {
      for (final p in o.photos) {
        try {
          await StorageService.delete(p);
        } catch (_) {
          // best-effort : un fichier orphelin dans le stockage est sans effet
          // visible ; la réinitialisation de la pièce doit aboutir.
        }
      }
      await ObservationsEdlDatasource.deleteById(o.id!);
    }
    await _db
        .from(_table)
        .update({
          'statut': 'vierge',
          'copied_obs_ids': <int>[],
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', e.id);
    DataCache.instance.invalidatePrefix(CacheKeys.edl);
  }
}
