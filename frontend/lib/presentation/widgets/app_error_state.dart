import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/user_message.dart';

/// État d'**erreur de chargement** standard : icône + phrase claire +
/// bouton « Réessayer ».
///
/// Règle du projet (docs/PATTERNS.md §6) : un chargement qui échoue ne montre
/// jamais `Erreur : $e` brut ni un écran blanc — il explique et offre de
/// recommencer. Compagnon d'`AppEmptyState` (même gabarit).
///
/// Usage typique dans un `FutureBuilder` :
/// ```dart
/// if (snap.hasError) {
///   return AppErrorState(error: snap.error!, onRetry: _reload);
/// }
/// ```
class AppErrorState extends StatelessWidget {
  /// Erreur brute ; traduite par [userMessage] (le détail va dans `debugPrint`).
  final Object error;

  /// Relance le chargement. Null = pas de bouton (déconseillé).
  final VoidCallback? onRetry;

  /// Phrase d'introduction. Défaut : « Impossible de charger cette page. ».
  final String title;

  const AppErrorState({
    super.key,
    required this.error,
    this.onRetry,
    this.title = 'Impossible de charger cette page.',
  });

  @override
  Widget build(BuildContext context) {
    final message = userMessage(error, contexte: 'AppErrorState');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: AppColors.error),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.titleLg,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.lg),
              AppButton.primary(
                label: 'Réessayer',
                icon: Icons.refresh,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
