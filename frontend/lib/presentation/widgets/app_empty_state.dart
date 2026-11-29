import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// État **vide** standard d'une liste/écran : icône + titre court + 1 phrase
/// qui explique ce qu'est la liste et quoi faire + action optionnelle.
///
/// Règle du projet (docs/PATTERNS.md §6) : un écran n'est jamais blanc ni
/// muet quand il n'a rien à montrer — il explique. Ce widget donne le même
/// ton et le même gabarit partout. Centré, il convient à une liste pleine
/// page ; pour une simple ligne « rien de nouveau » dans un panneau, un texte
/// en `AppTypography.bodyMd` + `onSurfaceVariant` suffit.
///
/// Les couleurs viennent de [AppColors] (jamais de valeur en dur), donc il suit
/// la palette courante, y compris le thème sombre.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;

  /// Phrase d'explication (« à quoi sert cette liste / comment la remplir »).
  final String message;

  /// Action principale (ex. `AppButton.primary(label: 'Ajouter…')`). Null = aucune.
  final Widget? action;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.outline),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: AppTypography.titleLg, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            Text(
              message,
              style: AppTypography.bodyMd
                  .copyWith(color: AppColors.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
