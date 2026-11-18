import 'package:habitafrance/data/datasources/candidatures.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/datasources/edl_details.dart';
import 'package:habitafrance/data/edl_prefill_logic.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Résultat de la reprise d'adresse d'un preneur.
class PreneurAddressOutcome {
  /// Adresse effectivement écrite sur le preneur (profil) — `null` si rien.
  final String? filled;

  /// L'adresse du profil était-elle lisible ? (`false` → afficher l'indication
  /// « n'a pas renseigné / masqué »).
  final bool readable;
  const PreneurAddressOutcome({this.filled, this.readable = false});
}

/// Pré-remplissage de l'EDL (F3) — couche fine, **lecture seule** côté profil.
///
/// N'ouvre AUCUNE lecture plus large que l'existant :
///  - adresse du locataire → RPC `bail_parties_adresses(edl)` (garde
///    `can_access_edl`, une ligne par partie du contrat — donc le locataire n'y
///    figure qu'une fois lié à l'EDL) ;
///  - candidats → `Demandes_Contact` (RLS) + RPC `demande_counterpart_profiles`
///    (le serveur ne renvoie que le nom, toujours visible) ;
///  - dossier → `Candidature_Documents` (seulement ce que le locataire a
///    partagé pour cette demande) ;
///  - compteurs → relevés d'un EDL du même immeuble déjà lisible par le bailleur.
/// Aucune écriture dans `Users_Client`.
class EdlPrefillDatasource {
  EdlPrefillDatasource._();

  static final _db = Supabase.instance.client;

  /// Candidats pour cette chambre (individuel) ou cet immeuble (location).
  /// Best-effort : toute erreur → liste vide (la recherche reste utilisable).
  static Future<List<CandidateSuggestion>> candidates({
    required int immeubleId,
    int? chambreId,
    Set<String> excludeLocataireIds = const {},
  }) async {
    try {
      final all = await DemandesContactDatasource.listByOwner();
      final relevant = all
          .where((d) => d.immeubleId == immeubleId)
          .toList();
      if (relevant.isEmpty) return const [];
      final names = await DemandesContactDatasource.counterpartProfiles(
        [for (final d in relevant) d.id],
      );
      final inputs = [
        for (final d in relevant)
          CandidateInput(
            demandeId: d.id,
            locataireId: d.locataireId,
            chambreId: d.chambreId,
            immeubleId: d.immeubleId,
            statut: d.statut.code,
            createdAt: d.createdAt,
            nom: names[d.id]?.fullName,
          ),
      ];
      return suggestCandidates(
        inputs,
        immeubleId: immeubleId,
        chambreId: chambreId,
        excludeLocataireIds: excludeLocataireIds,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Reprend l'adresse du profil dans le preneur [preneur] de l'EDL [edlId]
  /// (jamais d'écrasement d'une saisie). Écrit UNIQUEMENT dans
  /// `etat_de_lieux_preneurs`, jamais dans le profil du locataire.
  static Future<PreneurAddressOutcome> applyAddress({
    required int edlId,
    required EdlPreneur preneur,
  }) async {
    final lid = preneur.locataireId;
    if (lid == null || preneur.id == null) {
      return const PreneurAddressOutcome();
    }
    try {
      final rows =
          await _db.rpc('bail_parties_adresses', params: {'p_edl_id': edlId})
              as List;
      Map? mine;
      for (final r in rows) {
        if ((r as Map)['user_id'] == lid) mine = r;
      }
      final parts = mine == null
          ? null
          : AddressParts(
              adresse: mine['adresse'] as String?,
              codePostal: mine['code_postal'] as String?,
              ville: mine['ville'] as String?,
            );
      final decision = decidePreneurAddress(
        existing: preneur.adresse,
        profile: parts,
      );
      if (decision.fromProfile && decision.value != null) {
        await EdlDetailsDatasource.updatePreneur(
          preneur.id!,
          EdlPreneur(
            id: preneur.id,
            etatDesLieuxId: preneur.etatDesLieuxId,
            locataireId: preneur.locataireId,
            nom: preneur.nom,
            adresse: decision.value,
            ordre: preneur.ordre,
          ),
        );
        return PreneurAddressOutcome(filled: decision.value, readable: true);
      }
      return PreneurAddressOutcome(readable: decision.value != null);
    } catch (_) {
      return const PreneurAddressOutcome();
    }
  }

  /// Nombre de documents du dossier partagés par [locataireId] pour une
  /// demande sur ce bien ; `null` si aucune demande liée (rien à indiquer).
  static Future<int?> sharedDocsCount({
    required String locataireId,
    required int immeubleId,
    int? chambreId,
  }) async {
    try {
      final all = await DemandesContactDatasource.listByOwner();
      final mine = all
          .where(
            (d) =>
                d.locataireId == locataireId &&
                d.immeubleId == immeubleId &&
                (chambreId == null || d.chambreId == chambreId),
          )
          .toList();
      if (mine.isEmpty) return null;
      var n = 0;
      for (final d in mine) {
        n += (await CandidaturesDatasource.listActive(d.id)).length;
      }
      return n;
    } catch (_) {
      return null;
    }
  }

  /// Dernier index connu des compteurs (EDL commune finalisé le plus récent de
  /// l'immeuble de [edlId], autre que lui-même). Suggestion seulement.
  static Future<List<MeterSuggestion>> lastMetersForEdl(int edlId) async {
    try {
      final cur = await _db
          .from('etat_de_lieux')
          .select('immeuble_id')
          .eq('id', edlId)
          .maybeSingle();
      final immId = (cur?['immeuble_id'] as num?)?.toInt();
      if (immId == null) return const [];
      final prev = await _db
          .from('etat_de_lieux')
          .select('id, date_etat_lieux')
          .eq('immeuble_id', immId)
          .eq('partie', 'commune')
          .eq('situation', 'finalise')
          .eq('actif', true)
          .neq('id', edlId)
          .order('date_etat_lieux', ascending: false)
          .limit(3);
      for (final row in prev as List) {
        final releves = await EdlDetailsDatasource.listReleves(
          (row['id'] as num).toInt(),
        );
        final s = suggestMeters(
          releves,
          sourceDate: DateTime.tryParse('${row['date_etat_lieux']}'),
        );
        if (s.isNotEmpty) return s;
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }
}
