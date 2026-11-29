import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bandeau de l'aperçu du bail : une ou plusieurs parties n'ont pas d'adresse
/// (l'art. 3 du bail doit identifier le domicile des deux parties). Il
/// n'empêche pas l'impression, mais la **signature est bloquée** tant que
/// l'adresse manque (« Confirmer ma signature » grisé, cf.
/// `BailSignatureConfirmBar.blockedMessage`).
///
/// [message] = `adresseManquanteMessage(...)` ; rien n'est affiché s'il est null.
///
/// [onComplete] : raccourci **« Compléter mon adresse »**, à fournir seulement
/// quand c'est l'adresse de l'utilisateur courant qui manque (il ne peut pas
/// corriger celle d'une autre partie) ; sans lui, pas de bouton.
class BailAdresseBanner extends StatelessWidget {
  final String? message;
  final VoidCallback? onComplete;
  const BailAdresseBanner({super.key, required this.message, this.onComplete});

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.home_work_outlined,
                size: 20,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  m,
                  style: AppTypography.bodyMd.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          if (onComplete != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton.primary(
              key: const ValueKey('bail-completer-adresse'),
              label: 'Compléter mon adresse',
              icon: Icons.edit_location_alt_outlined,
              size: AppButtonSize.compact,
              onPressed: onComplete,
            ),
          ],
        ],
      ),
    );
  }
}
