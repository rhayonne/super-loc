import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bouton **« Filtres carte »** — n'apparaît que quand la carte est active
/// ([ListingsMapView]). Ouvre un popover à puces (une par [MapPoiCategory])
/// pour superposer des points d'intérêt externes (supermarchés, transports en
/// commun, stations de vélos…) issus d'OpenStreetMap.
///
/// Applique en direct (comme les toggles Location/Colocation de l'accueil) :
/// pas d'« Annuler »/« Appliquer », une puce = un aller-retour immédiat, donc
/// pas besoin de l'aller-retour d'un formulaire.
class MapPoiFilterButton extends StatefulWidget {
  final Set<MapPoiCategory> selected;
  final ValueChanged<Set<MapPoiCategory>> onChanged;

  const MapPoiFilterButton({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  State<MapPoiFilterButton> createState() => _MapPoiFilterButtonState();
}

class _MapPoiFilterButtonState extends State<MapPoiFilterButton> {
  final _portalCtrl = OverlayPortalController();
  final _link = LayerLink();

  void _toggle() =>
      _portalCtrl.isShowing ? _portalCtrl.hide() : _portalCtrl.show();

  void _toggleCategory(MapPoiCategory c, bool value) {
    final next = Set<MapPoiCategory>.from(widget.selected);
    value ? next.add(c) : next.remove(c);
    widget.onChanged(next);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = _portalCtrl.isShowing;
    final active = widget.selected.length;

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portalCtrl,
        overlayChildBuilder: _buildOverlay,
        child: Material(
          color: isOpen
              ? AppColors.primaryFixed
              : AppColors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.borderFull,
            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.55)),
          ),
          elevation: AppTheme.raisedButtonElevation,
          shadowColor: AppTheme.raisedButtonShadowColor,
          child: InkWell(
            borderRadius: AppRadius.borderFull,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 10,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.layers_outlined,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Filtres carte',
                    style: AppTypography.labelMd.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  if (active > 0) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: AppRadius.borderFull,
                      ),
                      child: Text(
                        '$active',
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onPrimary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    isOpen ? Icons.expand_less : Icons.expand_more,
                    size: 22,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _portalCtrl.hide();
              setState(() {});
            },
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, AppSpacing.xs),
          showWhenUnlinked: false,
          child: Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 6,
              borderRadius: AppRadius.borderLg,
              color: AppColors.surfaceContainerLowest,
              child: Container(
                width: 280,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.borderLg,
                  border: Border.all(color: AppColors.outlineVariant),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Afficher sur la carte',
                      style: AppTypography.labelMd.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Points issus d\'OpenStreetMap, autour de la zone affichée.',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (final c in MapPoiCategory.values)
                      _PoiCheckboxTile(
                        category: c,
                        checked: widget.selected.contains(c),
                        onChanged: (v) => _toggleCategory(c, v),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PoiCheckboxTile extends StatelessWidget {
  final MapPoiCategory category;
  final bool checked;
  final ValueChanged<bool> onChanged;
  const _PoiCheckboxTile({
    required this.category,
    required this.checked,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: AppRadius.borderMd,
      onTap: () => onChanged(!checked),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(category.icon, size: 18, color: category.color),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(category.label, style: AppTypography.bodyMd),
            ),
            Checkbox(
              value: checked,
              onChanged: (v) => onChanged(v ?? false),
              activeColor: AppColors.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}
