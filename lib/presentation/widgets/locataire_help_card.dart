import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/user_manual.dart';

/// Cartouche discret **« Besoin d'aide ? »** du tableau de bord du locataire.
///
/// Le locataire n'a pas de recherche d'aide dans la barre latérale (réservée au
/// propriétaire) : sans ce bloc, le seul chemin vers le manuel était un petit
/// bouton en pied de menu. Trois liens, tous vers le **même manuel** que le
/// bouton « Manuel utilisateur » de la barre latérale ([openUserManual]) :
/// l'accueil du manuel, « Comment signer mon bail ? » (page « Signer son état
/// des lieux », qui a la section « Puis le bail ») et « Comment payer ? » (page
/// « Suivre ses échéances »).
class LocataireHelpCard extends StatelessWidget {
  /// Remplace l'ouverture réelle (tests) : reçoit la page du manuel demandée.
  final void Function(String page)? onOpen;

  const LocataireHelpCard({super.key, this.onOpen});

  void _open(String page) =>
      onOpen != null ? onOpen!(page) : openUserManual(page: page);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('locataire-aide'),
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
          Row(
            children: [
              Icon(Icons.help_outline, size: 20, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text("Besoin d'aide ?", style: AppTypography.titleLg),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          // Wrap : les liens passent à la ligne sur un écran étroit.
          Wrap(
            spacing: AppSpacing.md,
            children: [
              TextButton.icon(
                key: const ValueKey('aide-manuel'),
                onPressed: () => _open(kManualIndexPage),
                icon: const Icon(Icons.menu_book_outlined, size: 16),
                label: const Text('Ouvrir le manuel utilisateur'),
              ),
              TextButton(
                key: const ValueKey('aide-bail'),
                onPressed: () => _open(kManualSignerPage),
                child: const Text('Comment signer mon bail ?'),
              ),
              TextButton(
                key: const ValueKey('aide-payer'),
                onPressed: () => _open(kManualPayerPage),
                child: const Text('Comment payer ?'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
