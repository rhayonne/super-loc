import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Pastille « Nature » d'une recette (Dépôt / Loyer / Remboursement / Autre).
/// Widget partagé : réutilisable côté locataire (« Mes Finances »).
///
/// Les couleurs évitent volontairement celles des pastilles de **statut**
/// (vert = reçu, rouge = retard) : la nature est une catégorie, pas un état.
class RecetteNatureBadge extends StatelessWidget {
  final RecetteNature nature;
  const RecetteNatureBadge({super.key, required this.nature});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (nature) {
      RecetteNature.depot => (
          AppColors.primaryFixed,
          AppColors.onPrimaryFixedVariant,
          Icons.lock_outline
        ),
      RecetteNature.loyer => (
          AppColors.surfaceContainerHigh,
          AppColors.onSurface,
          Icons.home_outlined
        ),
      RecetteNature.remboursement => (
          AppColors.secondaryContainer,
          AppColors.onSecondaryContainer,
          Icons.undo
        ),
      RecetteNature.autre => (
          AppColors.surfaceContainerHigh,
          AppColors.onSurface,
          Icons.receipt_long_outlined
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.borderFull),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(nature.label,
              style: AppTypography.labelSm.copyWith(color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
