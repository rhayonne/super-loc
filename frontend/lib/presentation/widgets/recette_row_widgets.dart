import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/widgets/recette_nature_badge.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

// Pièces d'affichage d'une ligne de recette, **partagées** entre l'onglet
// « Recettes » du propriétaire (`factures_list_page.dart`) et « Mes Finances »
// du locataire (`locataire_profil.dart`) : montant + acompte, pastille de
// statut (dont « Partiel »), date/mode de réception et carte (sous `AppBreakpoints.recettesTableToCards`, 1300 px).

/// Point de vue de celui qui regarde la ligne. `RecetteModel.sens` est écrit
/// du côté du propriétaire (`recevoir` = dû AU propriétaire) : le locataire
/// voit la même ligne à l'envers.
enum RecettePointDeVue { proprietaire, locataire }

/// `true` si, de ce point de vue, [r] est de l'argent que **le spectateur
/// doit payer** (loyer/dépôt pour le locataire ; remboursement pour le
/// propriétaire).
bool recetteEstAPayer(RecetteModel r, RecettePointDeVue pdv) =>
    (pdv == RecettePointDeVue.proprietaire) == r.isRemboursement;

/// Libellé + couleurs de la pastille de statut (fonction pure, testable).
/// Un paiement partiel garde le statut `a_recevoir` en base : la pastille
/// « Partiel » le dit.
(String, Color, Color) recetteStatutStyle(
  RecetteModel r,
  RecettePointDeVue pdv,
) {
  final payer = recetteEstAPayer(r, pdv);
  return switch (r.statut) {
    'recu' => (
      payer ? 'Payé' : 'Reçu',
      AppColors.tertiaryFixed,
      AppColors.onTertiaryFixedVariant,
    ),
    'en_retard' => (
      'En retard',
      AppColors.errorContainer,
      AppColors.onErrorContainer,
    ),
    _ => (
      r.isPartiel ? 'Partiel' : (payer ? 'À payer' : 'À recevoir'),
      AppColors.secondaryFixed,
      AppColors.onSecondaryFixedVariant,
    ),
  };
}

class RecetteStatutBadge extends StatelessWidget {
  final RecetteModel recette;
  final RecettePointDeVue pointDeVue;
  const RecetteStatutBadge({
    super.key,
    required this.recette,
    this.pointDeVue = RecettePointDeVue.proprietaire,
  });

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = recetteStatutStyle(recette, pointDeVue);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.borderFull),
      child: Text(label, style: AppTypography.labelSm.copyWith(color: fg)),
    );
  }
}

/// Montant dû + (acompte) « reçu X · reste Y », en chiffres mono.
class RecetteMontantCell extends StatelessWidget {
  final RecetteModel recette;
  final CrossAxisAlignment align;
  const RecetteMontantCell({
    super.key,
    required this.recette,
    this.align = CrossAxisAlignment.start,
  });

  static final _fmt = NumberFormat.currency(
    locale: 'fr_FR',
    symbol: '€',
    decimalDigits: 2,
  );

  @override
  Widget build(BuildContext context) {
    final r = recette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        Text(_fmt.format(r.montant), style: AppTypography.dataMd),
        if (r.isPartiel)
          Text(
            'reçu ${_fmt.format(r.montantRecuEffectif)} · reste ${_fmt.format(r.solde)}',
            key: const Key('montant_partiel'),
            style: AppTypography.dataSm.copyWith(color: AppColors.secondary),
          ),
      ],
    );
  }
}

/// Date + mode d'encaissement (« 15/11/2026 · Virement »), « — » sinon.
class RecetteReceptionText extends StatelessWidget {
  final RecetteModel recette;
  const RecetteReceptionText({super.key, required this.recette});

  @override
  Widget build(BuildContext context) {
    final d = recette.dernierPaiementLabel;
    if (d == null) return Text('—', style: AppTypography.bodyMd);
    final mode = recette.modePaiementLabel;
    return Text([d, ?mode].join(' · '), style: AppTypography.dataSm);
  }
}

/// Carte d'une recette (affichage sous `AppBreakpoints.recettesTableToCards`). [actions] : menu ⋮ côté
/// propriétaire, bouton quittance/reçu côté locataire.
class RecetteCard extends StatelessWidget {
  final RecetteModel recette;
  final Widget actions;
  final RecettePointDeVue pointDeVue;

  const RecetteCard({
    super.key,
    required this.recette,
    required this.actions,
    this.pointDeVue = RecettePointDeVue.proprietaire,
  });

  @override
  Widget build(BuildContext context) {
    final r = recette;
    // Le locataire ne voit pas son propre nom sur ses lignes.
    final sousTitre = [
      r.lieuLabel,
      if (pointDeVue == RecettePointDeVue.proprietaire) r.locataireNom,
    ].whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        border: Border.all(color: AppColors.outlineVariant),
        borderRadius: AppRadius.borderMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(r.echeanceLabel, style: AppTypography.dataMd),
              const SizedBox(width: AppSpacing.sm),
              RecetteNatureBadge(nature: r.nature),
              // Les actions se replient sur plusieurs lignes si la carte est
              // étroite (360 px : bouton principal + document + menu ⋮).
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: actions),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            r.libelle,
            style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (sousTitre.isNotEmpty)
            Text(
              sousTitre,
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RecetteMontantCell(recette: r),
              const Spacer(),
              RecetteStatutBadge(recette: r, pointDeVue: pointDeVue),
            ],
          ),
          if (r.dernierPaiementLabel != null) ...[
            const SizedBox(height: AppSpacing.xs),
            RecetteReceptionText(recette: r),
          ],
        ],
      ),
    );
  }
}
