import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/currency.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Conditions d'une annonce (loyer, dépôt, durée du bail, meublé, disponibilité)
//
// Une seule source pour les 4 écrans qui les montrent : carte de chambre,
// fiche chambre, fiche immeuble, « Mes chambres ». Les fonctions ci-dessous
// sont **pures** (testables sans Supabase) et renvoient `null` quand la donnée
// est inconnue — l'appelant n'affiche alors rien (jamais « null € »).
// ─────────────────────────────────────────────────────────────────────────────

/// Un loyer exploitable : renseigné ET strictement positif. Un `0` en base
/// veut dire « pas saisi », pas « gratuit ».
bool hasLoyer(double? prix) => prix != null && prix > 0;

/// « 420 € / mois » — `null` si le loyer est inconnu ou nul.
String? loyerLabel(double? prix) {
  if (!hasLoyer(prix)) return null;
  return '${formatEurosCompact(prix!)} / mois';
}

/// « à partir de 420 € / mois » — `null` si le loyer est inconnu ou nul.
String? loyerAPartirDeLabel(double? prix) {
  final l = loyerLabel(prix);
  return l == null ? null : 'à partir de $l';
}

/// Nombre de mois sans « .0 » parasite : 1 → « 1 », 1.5 → « 1,5 ».
String _moisNombre(double mois) {
  if (mois == mois.roundToDouble()) return mois.toInt().toString();
  return mois.toString().replaceAll('.', ',');
}

/// « 1 mois », « 1,5 mois » — `null` si inconnu ou nul.
String? depotMoisLabel(double? mois) {
  if (mois == null || mois <= 0) return null;
  return '${_moisNombre(mois)} mois';
}

/// Montant du dépôt de garantie = mois × loyer. `null` si l'un des deux manque.
double? depotMontant(double? mois, double? loyer) {
  if (mois == null || mois <= 0 || !hasLoyer(loyer)) return null;
  return mois * loyer!;
}

/// « 1 mois (420 €) » — `null` si le nombre de mois est inconnu ; le montant
/// n'est ajouté que si le loyer est connu.
String? depotDetailLabel(double? mois, double? loyer) {
  final m = depotMoisLabel(mois);
  if (m == null) return null;
  final montant = depotMontant(mois, loyer);
  return montant == null ? m : '$m (${formatEurosCompact(montant)})';
}

/// « 12 mois » — `null` si inconnu ou nul.
String? dureeBailLabel(int? mois) =>
    (mois == null || mois <= 0) ? null : '$mois mois';

/// Meublée / non meublée si l'immeuble l'a renseigné, sinon `null`.
bool? chambreMeublee(ChambreModel c, [ImmeublesModel? immeuble]) =>
    c.immeubleLocationMeuble ?? immeuble?.locationMeuble;

/// Puces compactes de la carte : « Meublée » · « Dépôt 1 mois » ·
/// « Bail 12 mois » — uniquement celles dont la donnée est connue.
List<String> chambreConditionChips(ChambreModel c, [ImmeublesModel? immeuble]) {
  final meublee = chambreMeublee(c, immeuble);
  final depot = depotMoisLabel(c.depotGarantieMois);
  final bail = dureeBailLabel(c.dureeBailMois);
  return [
    if (meublee != null) meublee ? 'Meublée' : 'Non meublée',
    if (depot != null) 'Dépôt $depot',
    if (bail != null) 'Bail $bail',
  ];
}

/// Libellé d'une chambre **louée** : « Libre à partir du JJ/MM/AAAA »
/// (lendemain de la fin du bail — voir `ChambreDisponibiliteModel.dateLibre`)
/// ou « Actuellement louée » quand la fin du bail est inconnue.
///
/// **Source unique** de cette phrase : carte de chambre, fiche, popup de la
/// carte géographique et « Mes Chambres » disent tous la même chose.
String loueeLabel(ChambreDisponibiliteModel? dispo) {
  final d = dispo?.dateLibre;
  return d != null
      ? 'Libre à partir du ${DateFormat('dd/MM/yyyy').format(d)}'
      : 'Actuellement louée';
}

/// La chambre est-elle libre ? [dispo] (RPC) prime ; à défaut le drapeau
/// `est_loue` de la chambre.
bool chambreEstDisponible(ChambreDisponibiliteModel? dispo, ChambreModel c) =>
    dispo?.disponible ?? !c.estLoue;

/// Disponibilité en clair. [dispo] (RPC) prime ; à défaut on retombe sur le
/// drapeau `est_loue` de la chambre.
String disponibiliteLabel(ChambreDisponibiliteModel? dispo, ChambreModel c) {
  if (chambreEstDisponible(dispo, c)) return 'Disponible immédiatement';
  return loueeLabel(dispo);
}

/// Libellé court pour un badge posé sur une photo : « Disponible », sinon
/// [loueeLabel].
String disponibiliteBadgeLabel(
  ChambreDisponibiliteModel? dispo,
  ChambreModel c,
) => chambreEstDisponible(dispo, c) ? 'Disponible' : loueeLabel(dispo);

/// Titre d'une liste de chambres qui montre **aussi** les chambres louées :
/// « Chambres (2) — 1 disponible ». Un titre « Chambres disponibles (2) »
/// au-dessus de deux chambres louées était faux.
String chambresSectionTitle(int total, int disponibles) {
  if (total == 0) return 'Chambres (0)';
  final suffixe = disponibles == 0
      ? 'aucune disponible'
      : disponibles == 1
      ? '1 disponible'
      : '$disponibles disponibles';
  return 'Chambres ($total) — $suffixe';
}

/// Plus petit loyer strictement positif d'une liste de chambres (« à partir
/// de »). `null` si aucune chambre n'a de loyer.
double? loyerMinimum(Iterable<ChambreModel> chambres) {
  double? min;
  for (final c in chambres) {
    final p = c.prixLoyer;
    if (!hasLoyer(p)) continue;
    if (min == null || p! < min) min = p;
  }
  return min;
}

/// Badge de disponibilité **superposé à une photo** (carte de chambre, popup
/// de la carte géographique) : « Disponible », « Libre à partir du … » ou
/// « Actuellement louée ».
///
/// Voile noir + texte blanc en dur : c'est un overlay sur photo, l'exception
/// documentée aux jetons de thème (une photo n'a pas de couleur de thème).
class DisponibiliteBadge extends StatelessWidget {
  final String label;
  final bool disponible;

  const DisponibiliteBadge({
    super.key,
    required this.label,
    required this.disponible,
  });

  /// Raccourci : libellé et état déduits de la RPC (ou de `est_loue`).
  factory DisponibiliteBadge.of(
    ChambreDisponibiliteModel? dispo,
    ChambreModel chambre, {
    Key? key,
  }) => DisponibiliteBadge(
    key: key,
    label: disponibiliteBadgeLabel(dispo, chambre),
    disponible: chambreEstDisponible(dispo, chambre),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: AppRadius.borderFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            disponible ? Icons.check_circle_outline : Icons.lock_clock,
            size: 13,
            color: Colors.white,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSm.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Loyer mis en évidence (chiffres comparables → police mono).
class LoyerText extends StatelessWidget {
  final double? prix;
  final TextStyle? style;
  const LoyerText({super.key, required this.prix, this.style});

  @override
  Widget build(BuildContext context) {
    final label = loyerLabel(prix);
    if (label == null) return const SizedBox.shrink();
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (style ?? AppTypography.dataMd).copyWith(
        color: AppColors.primary,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// Bloc « Conditions » de la fiche chambre : loyer, dépôt de garantie
/// (mois × loyer), durée du bail, meublé, disponibilité. Les lignes dont la
/// donnée est inconnue sont omises ; seul le loyer affiche « Non renseigné »,
/// parce que son absence est elle-même une information pour le visiteur.
class ChambreConditionsBlock extends StatelessWidget {
  final ChambreModel chambre;
  final ImmeublesModel? immeuble;
  final ChambreDisponibiliteModel? disponibilite;

  const ChambreConditionsBlock({
    super.key,
    required this.chambre,
    this.immeuble,
    this.disponibilite,
  });

  @override
  Widget build(BuildContext context) {
    final loyer = loyerLabel(chambre.prixLoyer);
    final depot = depotDetailLabel(chambre.depotGarantieMois, chambre.prixLoyer);
    final bail = dureeBailLabel(chambre.dureeBailMois);
    final meublee = chambreMeublee(chambre, immeuble);
    final dispo = disponibiliteLabel(disponibilite, chambre);
    final disponible = chambreEstDisponible(disponibilite, chambre);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Conditions', style: AppTypography.titleLg),
          const SizedBox(height: AppSpacing.sm),
          _ConditionRow(
            icon: Icons.euro,
            label: 'Loyer',
            value: loyer ?? 'Non renseigné',
            emphasized: loyer != null,
            muted: loyer == null,
          ),
          if (depot != null)
            _ConditionRow(
              icon: Icons.savings_outlined,
              label: 'Dépôt de garantie',
              value: depot,
            ),
          if (bail != null)
            _ConditionRow(
              icon: Icons.event_repeat_outlined,
              label: 'Durée du bail',
              value: bail,
            ),
          if (meublee != null)
            _ConditionRow(
              icon: Icons.chair_outlined,
              label: 'Logement',
              value: meublee ? 'Meublé' : 'Non meublé',
            ),
          _ConditionRow(
            icon: disponible ? Icons.check_circle_outline : Icons.lock_clock,
            label: 'Disponibilité',
            value: dispo,
          ),
        ],
      ),
    );
  }
}

class _ConditionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool emphasized;
  final bool muted;

  const _ConditionRow({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasized = false,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final valueStyle = emphasized
        ? AppTypography.dataMd.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          )
        : AppTypography.bodyMd.copyWith(
            color: muted ? AppColors.onSurfaceVariant : AppColors.onSurface,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Text(
            label,
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: valueStyle),
          ),
        ],
      ),
    );
  }
}
