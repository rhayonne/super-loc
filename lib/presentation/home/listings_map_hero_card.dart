import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/home/listings_map_card.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Le hero d'un **immeuble à plusieurs chambres** — même popup que
/// [ListingMapCard], mais un carrousel de chambres au lieu d'une seule. Ouvert
/// au-dessus du marqueur du bâtiment (`ListingsMapView` regroupe les annonces
/// par immeuble) quand celui-ci porte plus d'une annonce.
///
/// Un **seul** bouton fermer, au niveau du hero (pas un par page) — c'est lui
/// qui referme tout le groupe, pas juste la chambre affichée. Chaque page est
/// un [ListingMapCard] non décoré (`decorated: false`, `showCloseButton:
/// false`) : le cadre visuel (bordure/ombre) n'existe qu'une fois, au niveau
/// du hero.
class ListingMapHeroCard extends StatelessWidget {
  final List<ListingItem> items;

  /// Contrôle la page courante — géré par l'appelant (`ListingsMapView`) et
  /// non recréé à chaque `build` : un `PageController` neuf réinitialiserait
  /// la position du carrousel à chaque rebuild du parent (ex. bascule du
  /// fond de carte pendant que le hero est ouvert).
  final PageController controller;

  final double maxWidth;
  final VoidCallback onClose;
  final void Function(ListingItem item) onOpen;

  /// Voir la doc de `ListingMapCard.onItineraire` — appliqué à la chambre
  /// **affichée** dans le carrousel au moment du clic, pas à tout le groupe.
  final void Function(ListingItem item)? onItineraire;

  /// Hauteur approximative du hero (page + puces de pagination + bordure) —
  /// voir `ListingMapCard.estimatedHeight`.
  static const double estimatedHeight = ListingMapCard.heroPageHeight + 20;

  const ListingMapHeroCard({
    super.key,
    required this.items,
    required this.controller,
    required this.onClose,
    required this.onOpen,
    this.onItineraire,
    this.maxWidth = 300,
  });

  @override
  Widget build(BuildContext context) {
    final multiple = items.length > 1;

    return Container(
      width: maxWidth,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.lg),
                ),
                child: SizedBox(
                  height: ListingMapCard.heroPageHeight,
                  // Glisser (doigt, tactile, trackpad) fonctionne nativement ;
                  // les flèches ci-dessous couvrent le clic-glisser souris.
                  child: PageView.builder(
                    controller: controller,
                    itemCount: items.length,
                    itemBuilder: (context, i) => ListingMapCard(
                      item: items[i],
                      maxWidth: maxWidth,
                      decorated: false,
                      showCloseButton: false,
                      onClose: onClose,
                      onOpen: () => onOpen(items[i]),
                      onItineraire: onItineraire == null
                          ? null
                          : () => onItineraire!(items[i]),
                    ),
                  ),
                ),
              ),
              if (multiple) ...[
                Positioned(
                  left: 4,
                  top: 130,
                  child: _NavArrow(
                    icon: Icons.chevron_left,
                    tooltip: 'Chambre précédente',
                    onTap: () => controller.previousPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 130,
                  child: _NavArrow(
                    icon: Icons.chevron_right,
                    tooltip: 'Chambre suivante',
                    onTap: () => controller.nextPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  left: 4,
                  child: _CountBadge(count: items.length),
                ),
              ],
              // Fermer — unique pour tout le groupe, toujours au même endroit
              // quelle que soit la chambre affichée dans le carrousel.
              Positioned(
                top: 4,
                right: 4,
                child: _HeroCloseButton(onTap: onClose),
              ),
            ],
          ),
          if (multiple)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: _PageDots(controller: controller, count: items.length),
            ),
        ],
      ),
    );
  }
}

class _NavArrow extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _NavArrow({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black38,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final int count;
  const _CountBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black45,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(
        '$count chambres',
        style: AppTypography.labelSm.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _HeroCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _HeroCloseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Fermer',
      child: Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: const Padding(
            padding: EdgeInsets.all(6),
            child: Icon(Icons.close, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Puces indiquant la chambre affichée dans le carrousel — la puce active
/// s'allonge, convention courante des carrousels.
class _PageDots extends StatelessWidget {
  final PageController controller;
  final int count;
  const _PageDots({required this.controller, required this.count});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page = controller.hasClients && controller.page != null
            ? controller.page!.round()
            : controller.initialPage;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: i == page ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == page
                      ? AppColors.primary
                      : AppColors.outlineVariant,
                  borderRadius: AppRadius.borderFull,
                ),
              ),
          ],
        );
      },
    );
  }
}
