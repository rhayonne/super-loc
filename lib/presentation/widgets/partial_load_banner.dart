import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bandeau discret « une partie des données n'a pas pu être chargée ».
///
/// Pour un tableau de bord dont **certaines** lectures échouent (EDL,
/// notifications, échéances) alors que le reste s'affiche : on le dit au lieu
/// de laisser un bloc (ex. « Baux à signer ») disparaître en silence — un
/// tableau de bord vide ressemble à « rien à faire », et ce serait faux
/// (docs/PATTERNS.md §6 : l'erreur n'est jamais silencieuse).
class PartialLoadBanner extends StatelessWidget {
  final VoidCallback onRetry;

  /// Phrase affichée avant « Réessayer ».
  final String message;

  const PartialLoadBanner({
    super.key,
    required this.onRetry,
    this.message = "Certaines informations n'ont pas pu être chargées.",
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: AppRadius.borderMd,
          border: Border.all(color: AppColors.outlineVariant),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            Icon(Icons.info_outline, size: 18, color: AppColors.secondary),
            Text(
              message,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}
