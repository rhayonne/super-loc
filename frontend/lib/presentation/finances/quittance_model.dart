/// Quittance de loyer / reçu de dépôt / reçu de paiement partiel — **logique
/// pure** (aucun widget, aucun Supabase, aucune police PDF) : tout ce qui est
/// écrit sur le document est calculé ici, donc testable sans réseau
/// (`test/presentation/quittance_pdf_test.dart`).
///
/// Cadre légal (à faire valider par le bailleur — les formules ci-dessous sont
/// des **modèles usuels**, pas un conseil juridique) : art. 21 de la loi du
/// 6 juillet 1989 — le bailleur remet gratuitement une quittance à la demande
/// du locataire lorsque le loyer est payé **en entier** ; en cas de paiement
/// partiel, il délivre un **reçu** (et non une quittance).
library;

import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/users/proprietaires/acte_caution_pdf_builder.dart'
    show montantEnChiffres, montantEnLettres;
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart'
    show PartyAddress, composePartyAddress;

/// Texte imprimé quand une adresse n'est pas renseignée. « À compléter » (et
/// non « non renseignée ») : le document sort avec une mention légale en
/// attente, que la partie concernée doit compléter dans son profil.
const kQuittanceAdresseManquante = 'Adresse à compléter';

/// Bandeau d'aperçu (jamais imprimé) montré au LOCATAIRE quand l'adresse du
/// bailleur manque : il ne peut pas la corriger lui-même, il doit la demander.
const kQuittanceAdresseBailleurBandeauLocataire =
    'L\'adresse du bailleur n\'est pas renseignée : demandez-lui de la '
    'compléter pour que ce document soit une quittance complète';

/// L'adresse du bailleur manque-t-elle ? Même règle que ce que le PDF imprime
/// ([composePartyAddress], donc le même critère que la bannière du bail —
/// `BailUserInfo.adresseManquante`) : vide ⇒ adresse « à compléter ».
bool bailleurAdresseManquante(PartyAddress? adresse) =>
    composePartyAddress(adresse) == null;

/// Le bandeau « adresse du bailleur » doit-il s'afficher dans l'aperçu ?
/// Seulement pour quelqu'un d'AUTRE que le bailleur (le locataire) : le
/// bailleur, lui, est arrêté en amont par la porte `openQuittanceBailleur`.
bool quittanceAfficheBandeauAdresseBailleur(
  QuittanceData data, {
  required String? viewerId,
  required String ownerId,
}) =>
    viewerId != ownerId &&
    bailleurAdresseManquante(PartyAddress(adresse: data.bailleur.adresse));

/// Formule usuelle de la quittance (en cas d'acomptes antérieurs).
const kQuittanceAnnulationRecus =
    'Cette quittance annule tous les reçus qui ont pu être établis '
    'précédemment en cas de paiement partiel du montant du présent terme.';

/// Mention du reçu de dépôt de garantie.
const kRecuDepotSansValeurQuittance =
    'Ce reçu n\'a pas valeur de quittance de loyer.';

/// Mention du reçu partiel.
const kRecuPartielSansValeurQuittance =
    'Ce reçu ne vaut pas quittance : le terme n\'est pas intégralement payé.';

/// Pied de page des trois documents.
const kQuittanceGratuite =
    'Document remis gratuitement au locataire (art. 21 de la loi n° 89-462 '
    'du 6 juillet 1989).';

enum QuittanceKind {
  /// Loyer intégralement reçu.
  quittance,

  /// Dépôt de garantie intégralement reçu.
  recuDepot,

  /// Une partie seulement a été encaissée (loyer ou dépôt).
  recuPartiel,
}

/// Quel document (s'il y en a un) la ligne [r] permet-elle d'établir ?
///
/// - `sens = 'payer'` (remboursement) ou nature « autre » (décompte de
///   vétusté…) → `null` : aucun document de ce type.
/// - loyer intégralement reçu (`recu`, `montant_recu` null ou ≥ montant) →
///   [QuittanceKind.quittance] ;
/// - dépôt intégralement reçu → [QuittanceKind.recuDepot] ;
/// - quelque chose d'encaissé mais pas tout (`isPartiel`, ou `recu` avec un
///   `montant_recu` inférieur au dû — la base l'interdit, on reste défensif) →
///   [QuittanceKind.recuPartiel] ;
/// - rien d'encaissé → `null`.
QuittanceKind? quittanceKindOf(RecetteModel r) {
  if (r.isRemboursement) return null;
  final nature = r.nature;
  if (nature != RecetteNature.loyer && nature != RecetteNature.depot) {
    return null;
  }
  if (r.isPartiel) return QuittanceKind.recuPartiel;
  if (!r.isPaid) return null;
  final recu = r.montantRecu;
  if (recu != null && recu < r.montant - 0.004) return QuittanceKind.recuPartiel;
  return nature == RecetteNature.depot
      ? QuittanceKind.recuDepot
      : QuittanceKind.quittance;
}

/// Libellé du bouton : « Voir la quittance » pour une quittance, « Voir le
/// reçu » sinon. Le verbe lève l'ambiguïté avec le badge de statut « Reçu »
/// (loyer encaissé) affiché sur la même ligne.
String quittanceButtonLabel(QuittanceKind kind) =>
    kind == QuittanceKind.quittance ? 'Voir la quittance' : 'Voir le reçu';

String quittanceTitre(QuittanceKind kind) => switch (kind) {
      QuittanceKind.quittance => 'Quittance de loyer',
      QuittanceKind.recuDepot => 'Reçu de dépôt de garantie',
      QuittanceKind.recuPartiel => 'Reçu de paiement partiel',
    };

/// Premier et dernier jour du mois de [echeance] (`DateTime(y, m + 1, 0)`
/// gère décembre, février et les années bissextiles).
({DateTime debut, DateTime fin}) quittancePeriode(DateTime echeance) => (
      debut: DateTime(echeance.year, echeance.month, 1),
      fin: DateTime(echeance.year, echeance.month + 1, 0),
    );

String _dd(int n) => n.toString().padLeft(2, '0');

/// `JJ/MM/AAAA` — sans `intl` (aucune initialisation de locale requise).
String quittanceDate(DateTime d) => '${_dd(d.day)}/${_dd(d.month)}/${d.year}';

/// « du 01/12/2026 au 31/12/2026 ».
String quittancePeriodeLabel(DateTime echeance) {
  final p = quittancePeriode(echeance);
  return 'du ${quittanceDate(p.debut)} au ${quittanceDate(p.fin)}';
}

const _moisFr = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

/// « décembre 2026 ».
String quittanceMoisLabel(DateTime d) => '${_moisFr[d.month - 1]} ${d.year}';

/// Modes de règlement lisibles. La base accepte plus de codes que le sélecteur
/// (`recettes_mode_paiement_check`) : on les couvre tous ; un code inconnu est
/// rendu tel quel plutôt que perdu.
String? quittanceModeLabel(String? code) {
  if (code == null || code.trim().isEmpty) return null;
  const extra = {
    'carte': 'Carte bancaire',
    'prelevement': 'Prélèvement',
    'titre_service': 'Titre de service',
  };
  return extra[code] ?? kModesPaiement[code] ?? code;
}

/// « Payé le 02/12/2026 par virement. » / « Date de paiement non renseignée. »
String quittancePaiementLabel({
  required DateTime? datePaiement,
  required String? modePaiement,
}) {
  final mode = quittanceModeLabel(modePaiement);
  final date = datePaiement == null ? null : quittanceDate(datePaiement);
  if (date == null && mode == null) return 'Date et mode de paiement non renseignés.';
  final parts = <String>[
    if (date != null) 'Payé le $date' else 'Date de paiement non renseignée',
    if (mode != null) 'mode de règlement : ${mode.toLowerCase()}',
  ];
  return '${parts.join(' — ')}.';
}

/// Ventilation du terme. **Ne jamais inventer** : la ligne `Recettes` ne porte
/// qu'un montant. Le détail n'est affiché que s'il est cohérent avec les
/// montants connus du bien ([loyerHc] = loyer hors charges, [charges] = charges
/// fixes mensuelles) :
///
/// - montant = loyer HC + charges → détail loyer / charges / total ;
/// - montant = loyer HC alors que des charges fixes existent → « loyer hors
///   charges » **et** une note (les charges n'ont pas été appelées dans cette
///   échéance — dire « loyer et charges » serait faux) ;
/// - sinon → « Loyer et charges : X » (aucune ventilation disponible).
class QuittanceVentilation {
  final List<({String label, double montant})> lignes;
  final String? note;
  const QuittanceVentilation(this.lignes, {this.note});

  bool get detaillee => lignes.length > 1;
}

QuittanceVentilation quittanceVentilation({
  required double montant,
  double? loyerHc,
  double? charges,
}) {
  bool near(double a, double b) => (a - b).abs() < 0.01;
  final hc = (loyerHc != null && loyerHc > 0) ? loyerHc : null;
  final ch = (charges != null && charges > 0) ? charges : null;
  if (hc != null && ch != null && near(hc + ch, montant)) {
    return QuittanceVentilation([
      (label: 'Loyer hors charges', montant: hc),
      (label: 'Charges', montant: ch),
      (label: 'Total', montant: montant),
    ]);
  }
  if (hc != null && ch != null && near(hc, montant)) {
    return QuittanceVentilation(
      [(label: 'Loyer hors charges', montant: montant)],
      note: 'Les charges n\'ont pas été appelées dans cette échéance.',
    );
  }
  return QuittanceVentilation([(label: 'Loyer et charges', montant: montant)]);
}

/// Une partie au document (bailleur / locataire).
class QuittancePartie {
  final String nom;

  /// `null` = illisible ou absente → imprimé [kQuittanceAdresseManquante].
  final String? adresse;
  const QuittancePartie({required this.nom, this.adresse});

  String get adresseAffichee {
    final a = adresse?.trim() ?? '';
    return a.isEmpty ? kQuittanceAdresseManquante : a;
  }
}

/// « A », « A et B », « A, B et C ».
String quittanceNoms(List<String> noms) {
  final n = noms.where((e) => e.trim().isNotEmpty).map((e) => e.trim()).toList();
  if (n.isEmpty) return 'le locataire';
  if (n.length == 1) return n.first;
  return '${n.sublist(0, n.length - 1).join(', ')} et ${n.last}';
}

/// Tout ce qu'il faut pour écrire le document.
class QuittanceData {
  final QuittanceKind kind;
  final RecetteNature nature;
  final int recetteId;
  final double montant;
  final double montantRecu;
  final double solde;
  final DateTime dateEcheance;
  final DateTime? datePaiement;
  final String? modePaiement;
  final QuittancePartie bailleur;
  final List<QuittancePartie> locataires;

  /// « Colocation · Chambre Jardin » + adresse du bien (peut être vide).
  final String bienLabel;
  final String? bienAdresse;

  /// Ville du lieu d'émission (bailleur, sinon immeuble) — `null` = « Fait le ».
  final String? lieuEmission;
  final DateTime emisLe;
  final QuittanceVentilation ventilation;

  const QuittanceData({
    required this.kind,
    required this.nature,
    required this.recetteId,
    required this.montant,
    required this.montantRecu,
    required this.solde,
    required this.dateEcheance,
    required this.datePaiement,
    required this.modePaiement,
    required this.bailleur,
    required this.locataires,
    required this.bienLabel,
    this.bienAdresse,
    this.lieuEmission,
    required this.emisLe,
    required this.ventilation,
  });

  /// Construit les données à partir de la ligne et des parties **déjà lues**.
  /// `null` si la ligne n'ouvre droit à aucun document.
  static QuittanceData? from(
    RecetteModel r, {
    required QuittancePartie bailleur,
    required List<QuittancePartie> locataires,
    String? bienAdresse,
    String? lieuEmission,
    double? loyerHc,
    double? charges,
    required DateTime emisLe,
  }) {
    final kind = quittanceKindOf(r);
    if (kind == null) return null;
    final parties = locataires.isNotEmpty
        ? locataires
        : [QuittancePartie(nom: r.locataireNom ?? '')];
    return QuittanceData(
      kind: kind,
      nature: r.nature,
      recetteId: r.id,
      montant: r.montant,
      montantRecu: r.montantRecuEffectif,
      solde: r.solde,
      dateEcheance: r.dateEcheance,
      datePaiement: r.datePaiement,
      modePaiement: r.modePaiement,
      bailleur: bailleur,
      locataires: parties,
      bienLabel: r.lieuLabel,
      bienAdresse: bienAdresse,
      lieuEmission: lieuEmission,
      emisLe: emisLe,
      ventilation: quittanceVentilation(
          montant: r.montant, loyerHc: loyerHc, charges: charges),
    );
  }

  String get titre => quittanceTitre(kind);

  String get nomsLocataires => quittanceNoms([for (final l in locataires) l.nom]);

  /// Montant qui figure dans « reçu la somme de … » : le terme entier pour une
  /// quittance / un reçu de dépôt, l'**encaissé** pour un reçu partiel.
  double get montantAttestation => kind == QuittanceKind.recuPartiel ? montantRecu : montant;

  String get periodeLabel => quittancePeriodeLabel(dateEcheance);

  String get moisLabel => quittanceMoisLabel(dateEcheance);

  String get sommeLabel =>
      '${montantEnChiffres(montantAttestation)} (${montantEnLettres(montantAttestation)})';

  /// Phrase principale du document.
  String get corps {
    final de = nomsLocataires;
    final somme = sommeLabel;
    switch (kind) {
      case QuittanceKind.quittance:
        return 'Je soussigné(e) ${bailleur.nom}, propriétaire du logement '
            'désigné ci-dessus, déclare avoir reçu de $de la somme de $somme '
            'au titre du paiement du loyer et des charges de la période '
            '$periodeLabel, et lui en donne quittance, sous réserve de tous '
            'mes droits.';
      case QuittanceKind.recuDepot:
        return 'Je soussigné(e) ${bailleur.nom}, propriétaire du logement '
            'désigné ci-dessus, déclare avoir reçu de $de la somme de $somme '
            'au titre du dépôt de garantie (caution) de ce logement.';
      case QuittanceKind.recuPartiel:
        final objet = nature == RecetteNature.depot
            ? 'du dépôt de garantie (caution) de ce logement'
            : 'du loyer et des charges de la période $periodeLabel';
        return 'Je soussigné(e) ${bailleur.nom}, propriétaire du logement '
            'désigné ci-dessus, déclare avoir reçu de $de, à titre d\'acompte, '
            'la somme de $somme au titre $objet, dont le montant total est de '
            '${montantEnChiffres(montant)}.';
    }
  }

  /// Mentions complémentaires (ordre d'impression).
  List<String> get mentions => switch (kind) {
        QuittanceKind.quittance => [kQuittanceAnnulationRecus],
        QuittanceKind.recuDepot => [kRecuDepotSansValeurQuittance],
        QuittanceKind.recuPartiel => [
            'Solde restant dû : ${montantEnChiffres(solde)}.',
            kRecuPartielSansValeurQuittance,
          ],
      };

  String get paiementLabel => quittancePaiementLabel(
      datePaiement: datePaiement, modePaiement: modePaiement);

  /// « Fait à Paris, le 16/11/2026 » / « Fait le 16/11/2026 ».
  String get lieuDateLabel {
    final v = lieuEmission?.trim() ?? '';
    final d = quittanceDate(emisLe);
    return v.isEmpty ? 'Fait le $d' : 'Fait à $v, le $d';
  }

  /// Nom de fichier : sans accents ni espaces (sûr pour tous les systèmes).
  String get fileName {
    final slug = switch (kind) {
      QuittanceKind.quittance => 'quittance',
      QuittanceKind.recuDepot => 'recu_depot',
      QuittanceKind.recuPartiel => 'recu_partiel',
    };
    final p = quittancePeriode(dateEcheance).debut;
    return '${slug}_${p.year}-${_dd(p.month)}_$recetteId.pdf';
  }
}
