import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Invite à renseigner le téléphone dans « Mon Profil » quand il est vide.
///
/// Pourquoi : sur le nouveau backend, un numéro déjà utilisé par un autre
/// locataire actif est **écarté en silence** à la confirmation de l'e-mail
/// (le compte est créé quand même, sans téléphone — jamais d'erreur ni
/// d'oracle d'existence, `docs/infra/BACKEND_SPRING.md` § 11). La personne ne
/// le sait pas : c'est ici qu'on le lui dit, sans accuser personne.
///
/// [onAdd] : action « Ajouter » (ouvre l'édition du profil) ; `null` = pas de
/// bouton (déjà en édition).
class PhoneMissingHint extends StatelessWidget {
  final String? phone;
  final VoidCallback? onAdd;

  const PhoneMissingHint({super.key, required this.phone, this.onAdd});

  @override
  Widget build(BuildContext context) {
    if (phone != null && phone!.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.phone_outlined, size: 18, color: AppColors.secondary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Ajoutez votre numéro de téléphone : il facilite les échanges '
              'avec les personnes avec qui vous êtes en contact.',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
          if (onAdd != null) ...[
            const SizedBox(width: AppSpacing.sm),
            AppButton.edit(label: 'Ajouter', onPressed: onAdd),
          ],
        ],
      ),
    );
  }
}
