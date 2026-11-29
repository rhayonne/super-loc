// Logique PURE (sans Flutter ni Supabase) du pré-remplissage de l'EDL (F3).
//
// Principe : on ne reprend que ce que le locataire a déjà fourni ET que les
// voies d'accès existantes (RLS, RPC `bail_parties_adresses`,
// `demande_counterpart_profiles`) laissent lire au bailleur. Un champ
// non lisible n'est JAMAIS deviné : le champ reste vide, avec une indication.
// Rien n'est écrit ici ; testé dans test/data/edl_prefill_logic_test.dart.

import 'package:habitafrance/data/models/edl_details.dart';

/// D'où vient une valeur pré-remplie.
enum PrefillSource {
  profil('Profil du locataire'),
  candidature('Candidature'),
  edlPrecedent('EDL précédent'),
  bien('Bien');

  final String label;
  const PrefillSource(this.label);
}

/// Un champ pré-rempli (ou à compléter) affiché dans le bandeau.
class PrefilledField {
  /// Clé stable (ex. `adresse:<locataireId>`).
  final String key;
  final String label;

  /// `null`/vide = rien à reprendre (le champ reste à saisir à la main).
  final String? value;
  final PrefillSource source;

  /// Indication quand [value] est vide (ex. donnée masquée / non renseignée).
  final String? hint;

  /// Identifiant du preneur concerné (pour l'édition manuelle).
  final int? preneurId;

  /// `true` = valeur reprise automatiquement (selo « Pré-rempli ») ; `false` =
  /// saisie à la main.
  final bool auto;

  const PrefilledField({
    required this.key,
    required this.label,
    this.value,
    required this.source,
    this.hint,
    this.preneurId,
    this.auto = false,
  });

  bool get isFilled => value != null && value!.trim().isNotEmpty;
}

/// Indication quand l'adresse du locataire n'est pas lisible (non renseignée
/// OU masquée par lui). Volontairement courte : le bandeau vit dans une colonne
/// étroite, une longue phrase en italique s'y écrasait. L'action « Saisir »
/// reste proposée à côté.
const String kPrefillMasked = 'Adresse non communiquée';

/// Nombre de champs réellement pré-remplis automatiquement (valeur + auto).
int prefilledCount(Iterable<PrefilledField> fields) =>
    fields.where((f) => f.isFilled && f.auto).length;

/// « 3 champs pré-remplis » / « 1 champ pré-rempli » / « Aucun champ… ».
String prefillSummary(int n) => switch (n) {
  0 => 'Aucun champ pré-rempli',
  1 => '1 champ pré-rempli',
  _ => '$n champs pré-remplis',
};

/// Adresse postale lue (RPC `bail_parties_adresses`). Tous champs nullables.
class AddressParts {
  final String? adresse;
  final String? codePostal;
  final String? ville;
  const AddressParts({this.adresse, this.codePostal, this.ville});

  bool get isEmpty =>
      (adresse ?? '').trim().isEmpty &&
      (codePostal ?? '').trim().isEmpty &&
      (ville ?? '').trim().isEmpty;
}

/// Compose l'adresse d'un preneur. `Users_Client.adresse` contient déjà le
/// libellé BAN complet (avec code postal + ville) : on ne complète par
/// « CP Ville » que si ces éléments n'y figurent pas déjà. `null` si rien.
String? composeAddress(AddressParts? a) {
  if (a == null || a.isEmpty) return null;
  final base = (a.adresse ?? '').trim();
  final cp = (a.codePostal ?? '').trim();
  final ville = (a.ville ?? '').trim();
  final tail = [cp, ville].where((s) => s.isNotEmpty).join(' ');
  if (base.isEmpty) return tail.isEmpty ? null : tail;
  if (tail.isEmpty) return base;
  final lower = base.toLowerCase();
  final already =
      (cp.isEmpty || lower.contains(cp.toLowerCase())) &&
      (ville.isEmpty || lower.contains(ville.toLowerCase()));
  return already ? base : '$base, $tail';
}

/// Décide l'adresse à écrire sur le preneur. Priorité :
///   1. ce que le bailleur a déjà saisi à la main (jamais écrasé) ;
///   2. l'adresse lue côté profil (si lisible) ;
///   3. rien (champ vide + indication [kPrefillMasked]).
class AddressDecision {
  final String? value;

  /// `true` si [value] vient du profil (donc à signaler « Pré-rempli »).
  final bool fromProfile;
  const AddressDecision(this.value, {this.fromProfile = false});
}

AddressDecision decidePreneurAddress({
  required String? existing,
  required AddressParts? profile,
}) {
  if ((existing ?? '').trim().isNotEmpty) {
    return AddressDecision(existing!.trim());
  }
  final composed = composeAddress(profile);
  if (composed != null) return AddressDecision(composed, fromProfile: true);
  return const AddressDecision(null);
}

/// Champs « Adresse » à afficher pour chaque preneur.
/// [prefilledIds] = locataires dont l'adresse vient d'être reprise du profil.
List<PrefilledField> preneurFields(
  List<EdlPreneur> preneurs, {
  Set<String> prefilledIds = const {},
}) {
  return [
    for (final p in preneurs)
      PrefilledField(
        key: 'adresse:${p.id ?? p.locataireId ?? p.nom}',
        label: 'Adresse — ${p.nom ?? 'Locataire'}',
        value: (p.adresse ?? '').trim().isEmpty ? null : p.adresse!.trim(),
        source: PrefillSource.profil,
        auto:
            (p.adresse ?? '').trim().isNotEmpty &&
            p.locataireId != null &&
            prefilledIds.contains(p.locataireId),
        hint: (p.adresse ?? '').trim().isEmpty ? kPrefillMasked : null,
        preneurId: p.id,
      ),
  ];
}

// ── Candidats (Demandes_Contact entre un locataire et cette chambre) ─────────

/// Demande de contact réduite à ce qui sert au classement (pas de message).
class CandidateInput {
  final int demandeId;
  final String locataireId;
  final int? chambreId;
  final int? immeubleId;

  /// Code `statut` (`nouveau`/`non_repondu`/`repondu`/`ignore`).
  final String statut;
  final DateTime createdAt;

  /// Nom tel que renvoyé par la RPC (le nom n'est jamais masqué).
  final String? nom;
  const CandidateInput({
    required this.demandeId,
    required this.locataireId,
    this.chambreId,
    this.immeubleId,
    this.statut = 'nouveau',
    required this.createdAt,
    this.nom,
  });
}

class CandidateSuggestion {
  final int demandeId;
  final String locataireId;
  final String nom;

  /// `true` = demande portant sur CETTE chambre ; `false` = sur l'immeuble.
  final bool exactChambre;
  const CandidateSuggestion({
    required this.demandeId,
    required this.locataireId,
    required this.nom,
    required this.exactChambre,
  });
}

/// Candidats à suggérer en tête de la recherche.
///  - EDL individuel ([chambreId] connu) : demandes sur cette chambre d'abord,
///    puis demandes « immeuble » (sans chambre) du même immeuble ;
///  - bail location ([chambreId] null) : toute demande de l'immeuble ;
///  - `ignore` écarté ; locataires déjà choisis écartés ; 1 par locataire
///    (la plus récente, en privilégiant la chambre exacte) ; max [max].
List<CandidateSuggestion> suggestCandidates(
  Iterable<CandidateInput> demandes, {
  required int immeubleId,
  int? chambreId,
  Set<String> excludeLocataireIds = const {},
  int max = 5,
}) {
  final byLoc = <String, (CandidateInput, bool)>{};
  for (final d in demandes) {
    if (d.statut == 'ignore') continue;
    if (excludeLocataireIds.contains(d.locataireId)) continue;
    final exact = chambreId != null && d.chambreId == chambreId;
    final immeubleLevel =
        d.immeubleId == immeubleId && (chambreId == null || d.chambreId == null);
    if (!exact && !immeubleLevel) continue;
    final cur = byLoc[d.locataireId];
    final better =
        cur == null ||
        (exact && !cur.$2) ||
        (exact == cur.$2 && d.createdAt.isAfter(cur.$1.createdAt));
    if (better) byLoc[d.locataireId] = (d, exact);
  }
  final list = byLoc.values.toList()
    ..sort((a, b) {
      if (a.$2 != b.$2) return a.$2 ? -1 : 1;
      return b.$1.createdAt.compareTo(a.$1.createdAt);
    });
  return [
    for (final e in list.take(max))
      CandidateSuggestion(
        demandeId: e.$1.demandeId,
        locataireId: e.$1.locataireId,
        nom: (e.$1.nom ?? '').trim().isEmpty ? 'Locataire' : e.$1.nom!.trim(),
        exactChambre: e.$2,
      ),
  ];
}

// ── Dossier ──────────────────────────────────────────────────────────────────

/// Indicateur du dossier partagé. [total] inconnu (le bailleur ne voit que ce
/// qui lui est partagé) → « N document(s) partagé(s) ».
String dossierIndicator(int shared, {int? total}) {
  if (total != null && total > 0) {
    return 'Dossier : $shared/$total documents partagés';
  }
  return switch (shared) {
    0 => 'Dossier : aucun document partagé',
    1 => 'Dossier : 1 document partagé',
    _ => 'Dossier : $shared documents partagés',
  };
}

// ── Compteurs : dernier index connu (suggestion seulement) ───────────────────

class MeterSuggestion {
  final ReleveCategorie categorie;
  final String? type;
  final double index;
  final String? unite;
  final DateTime? sourceDate;
  const MeterSuggestion({
    required this.categorie,
    this.type,
    required this.index,
    this.unite,
    this.sourceDate,
  });
}

/// Relevés de l'EDL précédent → suggestions (ceux qui ont un index).
List<MeterSuggestion> suggestMeters(
  Iterable<EdlReleve> previous, {
  DateTime? sourceDate,
}) => [
  for (final r in previous)
    if (r.valeurIndex != null)
      MeterSuggestion(
        categorie: r.categorie,
        type: r.type,
        index: r.valeurIndex!,
        unite: r.unite,
        sourceDate: sourceDate,
      ),
];

/// Suggestion pour une catégorie (et un type si fourni et identique).
MeterSuggestion? meterFor(
  Iterable<MeterSuggestion> all,
  ReleveCategorie cat, {
  String? type,
}) {
  final inCat = all.where((m) => m.categorie == cat).toList();
  if (inCat.isEmpty) return null;
  final t = (type ?? '').trim().toLowerCase();
  if (t.isNotEmpty) {
    for (final m in inCat) {
      if ((m.type ?? '').trim().toLowerCase() == t) return m;
    }
  }
  return inCat.first;
}

/// Texte grisé affiché dans le champ Index (jamais écrit tant que non confirmé).
String meterHint(MeterSuggestion m) {
  final v = m.index == m.index.roundToDouble()
      ? m.index.toInt().toString()
      : m.index.toString();
  final u = (m.unite ?? '').isEmpty ? '' : ' ${m.unite}';
  final d = m.sourceDate;
  final when = d == null
      ? ''
      : ' (EDL du ${d.day.toString().padLeft(2, '0')}/'
            '${d.month.toString().padLeft(2, '0')}/${d.year})';
  return 'Dernier index connu : $v$u$when';
}
