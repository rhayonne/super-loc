import 'package:habitafrance/utils/date_time_utils.dart';
import 'package:intl/intl.dart';

/// Nature d'une ligne de recette — ce que le propriétaire/locataire doit
/// pouvoir lire d'un coup d'œil (un dépôt de garantie et un 1er loyer du même
/// jour sont deux lignes de même montant).
enum RecetteNature {
  depot('Dépôt'),
  loyer('Loyer'),
  remboursement('Remboursement'),
  autre('Autre');

  final String label;
  const RecetteNature(this.label);
}

/// Modes de règlement acceptés (`mode_paiement`) — codes = ceux de
/// `Payment_Types_Reference` (contrainte `recettes_mode_paiement_check`).
/// L'ordre est celui du sélecteur.
const Map<String, String> kModesPaiement = {
  'virement': 'Virement',
  'cheque': 'Chèque',
  'especes': 'Espèces',
  'wero': 'Wero',
  'paypal': 'PayPal',
  'autre': 'Autre',
};

class RecetteModel {
  final int id;
  final String ownerId;
  final String? locataireId;
  final int? edlId;
  final int? immeubleId;
  final int? chambreId;
  final double montant;
  final DateTime dateEcheance;
  final DateTime? datePaiement;

  /// 'a_recevoir' | 'recu' | 'en_retard'
  final String statut;

  /// 'recevoir' (défaut, argent dû au propriétaire) | 'payer' (argent dû par
  /// le propriétaire, ex. remboursement de caution) — vu à l'inverse par le
  /// locataire (une ligne `sens=payer` est « à recevoir » pour lui).
  final String sens;
  final String? notes;
  final DateTime createdAt;

  /// Détail de l'encaissement (migration `recettes_paiement_detail`).
  /// `montantRecu` = cumul encaissé ; NULL sur une ligne `recu` historique =
  /// soldée (voir [montantRecuEffectif]).
  final String? modePaiement;
  final double? montantRecu;

  // Champs joints (lecture seule)
  final String? immeubleNom;
  final String? chambreNom;
  final String? locataireNom;

  const RecetteModel({
    required this.id,
    required this.ownerId,
    this.locataireId,
    this.edlId,
    this.immeubleId,
    this.chambreId,
    required this.montant,
    required this.dateEcheance,
    this.datePaiement,
    this.statut = 'a_recevoir',
    this.sens = 'recevoir',
    this.notes,
    required this.createdAt,
    this.modePaiement,
    this.montantRecu,
    this.immeubleNom,
    this.chambreNom,
    this.locataireNom,
  });

  static final _fmt = DateFormat('MMMM yyyy', 'fr_FR');
  static final _dateFmt = DateFormat('dd/MM/yyyy');

  String get moisLabel => _fmt.format(dateEcheance);
  String get echeanceLabel => _dateFmt.format(dateEcheance);
  /// Date de réception **uniquement quand la ligne est soldée** (`recu`) : un
  /// paiement partiel ne doit pas s'afficher « payé le … » (le locataire lit
  /// encore ce champ). Pour l'acompte, voir [dernierPaiementLabel].
  String? get paiementLabel =>
      isPaid && datePaiement != null ? _dateFmt.format(datePaiement!) : null;

  /// Date du dernier encaissement (soldé ou non).
  String? get dernierPaiementLabel =>
      datePaiement != null ? _dateFmt.format(datePaiement!) : null;

  String? get modePaiementLabel =>
      modePaiement == null ? null : (kModesPaiement[modePaiement!] ?? modePaiement);

  /// Montant déjà encaissé : `montant_recu`, sinon (ligne `recu` historique)
  /// le montant dû, sinon 0.
  double get montantRecuEffectif => montantRecu ?? (isPaid ? montant : 0);

  /// Reste à encaisser (≥ 0, arrondi au centime).
  double get solde {
    final v = _round2(montant) - _round2(montantRecuEffectif);
    return v < 0 ? 0 : _round2(v);
  }

  /// Paiement partiel : quelque chose a été encaissé mais la ligne n'est pas
  /// soldée (le `statut` reste `a_recevoir`/`en_retard` — pas de statut
  /// `partiel`, voir la migration).
  bool get isPartiel => !isPaid && montantRecuEffectif > 0.004;

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// Nature déduite de `notes`/`sens` (voir [natureOf]).
  RecetteNature get nature => natureOf(notes: notes, sens: sens);

  /// Libellé distinct : « Dépôt de garantie » / « Loyer — décembre 2026 » /
  /// « Remboursement de la caution » / texte libre de la ligne.
  String get libelle => libelleOf(
        nature: nature,
        notes: notes,
        moisLabel: moisLabel,
      );

  /// Règle pure de nature. Priorité : `sens='payer'` → remboursement ; notes
  /// commençant par « Dépôt de garantie » → dépôt ; notes vides/nulles → loyer
  /// (les échéances de bail sont générées sans note) ; sinon → autre
  /// (ex. décompte de vétusté).
  static RecetteNature natureOf({String? notes, String sens = 'recevoir'}) {
    if (sens == 'payer') return RecetteNature.remboursement;
    final n = (notes ?? '').trim().toLowerCase();
    if (n.startsWith('dépôt de garantie') || n.startsWith('depot de garantie')) {
      return RecetteNature.depot;
    }
    if (n.isEmpty) return RecetteNature.loyer;
    return RecetteNature.autre;
  }

  /// Libellé pur — [moisLabel] est injecté (testable sans locale).
  static String libelleOf({
    required RecetteNature nature,
    String? notes,
    required String moisLabel,
  }) {
    final n = (notes ?? '').trim();
    switch (nature) {
      case RecetteNature.depot:
        return 'Dépôt de garantie';
      case RecetteNature.loyer:
        return 'Loyer — $moisLabel';
      case RecetteNature.remboursement:
        if (n.isEmpty || n.toLowerCase().contains('caution')) {
          return 'Remboursement de la caution';
        }
        return n;
      case RecetteNature.autre:
        return n.isEmpty ? 'Autre' : n;
    }
  }
  bool get isPaid => statut == 'recu';
  bool get isLate => statut == 'en_retard';
  bool get isRemboursement => sens == 'payer';
  String get lieuLabel =>
      [immeubleNom, chambreNom].whereType<String>().join(' · ');

  factory RecetteModel.fromMap(Map<String, dynamic> m) {
    final imm = m['Immeubles'] as Map<String, dynamic>?;
    final ch = m['Chambres'] as Map<String, dynamic>?;
    final loc = m['Users_Client'] as Map<String, dynamic>?;
    return RecetteModel(
      id: m['id'] as int,
      ownerId: m['owner_id'] as String,
      locataireId: m['locataire_id'] as String?,
      edlId: m['etat_de_lieux_id'] as int?,
      immeubleId: m['immeuble_id'] as int?,
      chambreId: m['chambre_id'] as int?,
      montant: (m['montant'] as num).toDouble(),
      dateEcheance: DateTime.parse(m['date_echeance'] as String),
      datePaiement: m['date_paiement'] != null
          ? DateTime.parse(m['date_paiement'] as String)
          : null,
      statut: m['statut'] as String? ?? 'a_recevoir',
      sens: m['sens'] as String? ?? 'recevoir',
      notes: m['notes'] as String?,
      createdAt: parseTimestamptz(m['created_at'] as String),
      modePaiement: m['mode_paiement'] as String?,
      montantRecu: (m['montant_recu'] as num?)?.toDouble(),
      immeubleNom: imm?['name'] as String?,
      chambreNom: ch?['room_name'] as String?,
      locataireNom: loc?['full_name'] as String?,
    );
  }

  RecetteModel copyWith({
    String? statut,
    DateTime? datePaiement,
    bool clearPaiement = false,
    String? modePaiement,
    double? montantRecu,
    bool clearDetailPaiement = false,
  }) {
    return RecetteModel(
      id: id,
      ownerId: ownerId,
      locataireId: locataireId,
      edlId: edlId,
      immeubleId: immeubleId,
      chambreId: chambreId,
      montant: montant,
      dateEcheance: dateEcheance,
      datePaiement: clearPaiement ? null : (datePaiement ?? this.datePaiement),
      statut: statut ?? this.statut,
      sens: sens,
      notes: notes,
      createdAt: createdAt,
      modePaiement:
          clearDetailPaiement ? null : (modePaiement ?? this.modePaiement),
      montantRecu: clearDetailPaiement ? null : (montantRecu ?? this.montantRecu),
      immeubleNom: immeubleNom,
      chambreNom: chambreNom,
      locataireNom: locataireNom,
    );
  }
}
