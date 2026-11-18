import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bandeau de l'aperçu du bail : une ou plusieurs parties n'ont pas d'adresse
/// (l'art. 3 du bail doit identifier le domicile des deux parties). Il
/// n'empêche pas l'impression, mais la **signature est bloquée** tant que
/// l'adresse manque (« Confirmer ma signature » grisé, cf.
/// `BailSignatureConfirmBar.blockedMessage`).
///
/// [message] = `adresseManquanteMessage(...)` ; rien n'est affiché s'il est null.
class BailAdresseBanner extends StatelessWidget {
  final String? message;
  const BailAdresseBanner({super.key, required this.message});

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
      child: Row(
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
    );
  }
}
