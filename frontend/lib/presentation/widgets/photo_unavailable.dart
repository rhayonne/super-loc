import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Espace réservé quand une image **ne peut pas être affichée** : fichier
/// disparu (référence cassée vers l'ancien Storage), accès retiré, réseau
/// coupé. Dit « indisponible » plutôt que de laisser un trou invisible, un
/// spinner sans fin ou l'icône d'erreur du navigateur.
///
/// S'adapte à la place disponible (`LayoutBuilder`, pas la taille de la
/// fenêtre) : une vignette de 40 px n'affiche que l'icône ; l'information
/// reste lisible par un lecteur d'écran dans tous les cas.
class PhotoUnavailable extends StatelessWidget {
  /// Texte affiché (et annoncé). Défaut : « Photo indisponible ».
  final String label;

  const PhotoUnavailable({super.key, this.label = 'Photo indisponible'});

  /// En-dessous de ces dimensions, le texte ne tiendrait plus lisiblement.
  static const double _minTextWidth = 96;
  static const double _minTextHeight = 64;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.hasBoundedWidth ? c.maxWidth : _minTextWidth;
        final h = c.hasBoundedHeight ? c.maxHeight : _minTextHeight;
        final showText = w >= _minTextWidth && h >= _minTextHeight;
        final iconSize = (h < 36 || w < 36) ? 16.0 : (showText ? 28.0 : 22.0);
        return Semantics(
          label: label,
          container: true,
          excludeSemantics: true,
          child: Container(
            width: c.hasBoundedWidth ? double.infinity : null,
            height: c.hasBoundedHeight ? double.infinity : null,
            color: AppColors.surfaceContainerHigh,
            alignment: Alignment.center,
            child: showText
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.image_not_supported_outlined,
                        size: iconSize,
                        color: AppColors.onSurfaceVariant,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : Icon(
                    Icons.image_not_supported_outlined,
                    size: iconSize,
                    color: AppColors.onSurfaceVariant,
                  ),
          ),
        );
      },
    );
  }
}
