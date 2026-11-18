import 'package:intl/intl.dart';
import 'package:habitafrance/data/models/edl_details.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Lignes « sans état d'usure » d'un état des lieux (fonctions PURES)
//
// Une ligne d'inventaire sans `etat_usure` apparaît « — » dans le document
// signé. Ces helpers comptent ces lignes par pièce/chambre pour (1) avertir le
// propriétaire avant « Finaliser et signer », (2) avertir le locataire avant
// « Accepter et signer », (3) afficher un compteur dans l'accordéon d'une
// pièce. Aucun accès réseau, aucun widget : testable tel quel.

/// Légende des codes d'état d'usure (infobulle + tableau).
const String kEtatUsureLegende =
    "État d'usure : N = Neuf · B = Bon état · U = État d'usage · "
    'M = Mauvais état · « — » = non renseigné.';

/// Aide du compteur « k/6 » de l'en-tête d'une pièce : ce n'est PAS un état
/// d'usure, c'est l'avancement du plan de murs.
const String kCompteurMursAide =
    'Compteur k/6 : nombre de zones du plan (4 murs, sol, plafond) qui '
    'contiennent au moins une observation. Il ne concerne pas les états '
    "d'usure du tableau d'inventaire.";

/// Une ligne est « sans état » si `etat_usure` est null ou vide.
bool ligneSansEtat(EdlLigne l) => (l.etatUsure ?? '').trim().isEmpty;

/// Nombre de lignes sans état d'UNE section.
int countSansEtat(EdlSection s) => s.lignes.where(ligneSansEtat).length;

/// Section (pièce/chambre) contenant des lignes sans état.
class EdlEtatManquant {
  final String section;
  final int sansEtat;
  final int total;
  const EdlEtatManquant({
    required this.section,
    required this.sansEtat,
    required this.total,
  });
}

/// Une entrée par section **qui contient au moins une ligne sans état**
/// (les sections vides, sans ligne, sont ignorées). L'ordre d'entrée est
/// conservé. Plusieurs listes de sections (ex. chambre + parties communes)
/// peuvent être passées à la suite.
List<EdlEtatManquant> lignesSansEtatParSection(Iterable<EdlSection> sections) {
  final out = <EdlEtatManquant>[];
  for (final s in sections) {
    final n = countSansEtat(s);
    if (n > 0) {
      out.add(
        EdlEtatManquant(section: s.nom.trim(), sansEtat: n, total: s.lignes.length),
      );
    }
  }
  return out;
}

/// Total de lignes sans état.
int totalSansEtat(Iterable<EdlEtatManquant> manquants) =>
    manquants.fold(0, (a, m) => a + m.sansEtat);

/// Liste de pièces tronquée : « A (3), B (2), C (1) et 2 autres ».
String _piecesLabel(List<EdlEtatManquant> m, {int max = 3}) {
  final shown = m.take(max).map((e) => '${e.section} (${e.sansEtat})').toList();
  final reste = m.length - shown.length;
  final base = shown.join(', ');
  if (reste <= 0) return base;
  return '$base et $reste ${reste == 1 ? 'autre' : 'autres'}';
}

/// Ligne d'alerte du récapitulatif de finalisation (propriétaire), ou `null`
/// quand rien ne manque. Non bloquante.
String? edlEtatsManquantsAvertissement(List<EdlEtatManquant> manquants) {
  final n = totalSansEtat(manquants);
  if (n == 0) return null;
  final pieces = _piecesLabel(manquants);
  if (n == 1) {
    return '1 ligne sans état dans $pieces — elle apparaîtra « — » dans le '
        'document signé.';
  }
  return '$n lignes sans état dans $pieces — elles apparaîtront « — » dans le '
      'document signé.';
}

/// Texte du bandeau affiché au locataire avant « Accepter et signer », ou
/// `null` quand tout est renseigné.
String? edlEtatsManquantsMessageLocataire(List<EdlEtatManquant> manquants) {
  final n = totalSansEtat(manquants);
  if (n == 0) return null;
  final pieces = _piecesLabel(manquants);
  final lignes = n == 1 ? '1 ligne' : '$n lignes';
  return "Certaines pièces n'ont pas été renseignées par le propriétaire : "
      '$lignes sans état d\'usure ($pieces). Elles apparaîtront « — » dans le '
      'document que vous allez signer ; vérifiez-les avant de signer.';
}

/// Remplace une ligne (par `id`) dans une liste de sections — retourne une
/// NOUVELLE liste ; les sections sans cette ligne sont renvoyées telles
/// quelles. Sert à garder le compteur à jour après une saisie.
List<EdlSection> withLigneRemplacee(List<EdlSection> sections, EdlLigne ligne) {
  if (ligne.id == null) return sections;
  return [
    for (final s in sections)
      if (s.id == ligne.sectionId && s.lignes.any((l) => l.id == ligne.id))
        EdlSection(
          id: s.id,
          etatDesLieuxId: s.etatDesLieuxId,
          nom: s.nom,
          ordre: s.ordre,
          commentaireGlobal: s.commentaireGlobal,
          lignes: [for (final l in s.lignes) l.id == ligne.id ? ligne : l],
        )
      else
        s,
  ];
}

// ─────────────────────────────────────────────────────────────────────────────
// Libellés de lecture seule des relevés et des clés (vue locataire)

String _indexLabel(double v) {
  final rond = v == v.roundToDouble();
  return rond ? v.toInt().toString() : v.toString().replaceAll('.', ',');
}

/// Détail d'un relevé : catégorie · n° de série · index + unité · état ·
/// fonctionnement · observations (les champs vides sont omis).
String edlReleveSubtitle(EdlReleve r) {
  String? nonVide(String? t) => (t == null || t.trim().isEmpty) ? null : t.trim();
  final unite = nonVide(r.unite);
  return [
    r.categorie.label,
    if (nonVide(r.numeroSerie) != null) 'N° ${r.numeroSerie!.trim()}',
    if (r.valeurIndex != null)
      'Index ${_indexLabel(r.valeurIndex!)}${unite != null ? ' $unite' : ''}',
    if (nonVide(r.etatUsure) != null) etatUsureLabel(r.etatUsure),
    if (nonVide(r.fonctionnement) != null) nonVide(r.fonctionnement)!,
    if (nonVide(r.observations) != null) nonVide(r.observations)!,
  ].join(' · ');
}

/// Détail d'une clé : « x2 · remise ce jour · 16/11/2026 · commentaire ».
String edlCleSubtitle(EdlCle c) {
  final commentaire = (c.commentaire ?? '').trim();
  return [
    if (c.nombre != null) 'x${c.nombre}',
    if (c.remiseCeJour) 'remise ce jour',
    if (c.dateRemise != null) DateFormat('dd/MM/yyyy').format(c.dateRemise!),
    if (commentaire.isNotEmpty) commentaire,
  ].join(' · ');
}

/// Mode de règlement de la caution + coordonnées saisies par le propriétaire
/// (« à qui / où payer ») : « Virement (SEPA) — IBAN : FR76… ». `null` quand le
/// mode n'est pas choisi (le récapitulatif affiche alors « Non renseigné »).
String? edlCautionLabel(String? modeLabel, Map<String, dynamic>? details) {
  if (modeLabel == null || modeLabel.trim().isEmpty) return null;
  String? v(String k) {
    final t = (details?[k] as String?)?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  final parts = <String>[
    if (v('banque') != null) 'Banque : ${v('banque')}',
    if (v('numero') != null) 'Chèque n° ${v('numero')}',
    if (v('titulaire') != null) 'Titulaire : ${v('titulaire')}',
    if (v('iban') != null) 'IBAN : ${v('iban')}',
    if (v('reference') != null) 'Référence : ${v('reference')}',
  ];
  return parts.isEmpty ? modeLabel : '$modeLabel — ${parts.join(', ')}';
}

/// Bailleur à qui le loyer est dû : premier nom non vide, sinon
/// [kBeneficiaireInconnu] — la ligne reste visible (« Non renseigné ») au lieu
/// de disparaître en silence.
String edlBeneficiaire(String? bailleurNom, String? proprietaireNom) {
  for (final n in [bailleurNom, proprietaireNom]) {
    final t = n?.trim();
    if (t != null && t.isNotEmpty) return t;
  }
  return kBeneficiaireInconnu;
}

const String kBeneficiaireInconnu = 'Non renseigné';
