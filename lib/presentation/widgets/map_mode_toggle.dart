import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bascule **« Voir la carte »** — source unique de ce bouton.
///
/// Il se pose à côté du bouton « Filtres », dont il reprend exactement le
/// gabarit (pilule, élévation, bordure teintée, **padding identique** — même
/// famille de boutons que [FilterButton] et `_BienTypeToggleButton`) : ce
/// sont des commandes de la même barre, et rien ne justifierait qu'elles
/// n'aient pas la même taille. Une bascule, pas un filtre — elle change la
/// **façon de regarder** les mêmes résultats, jamais leur contenu.
///
/// **Responsive** : sous [_seuilCompact] de largeur disponible, seul l'icône
/// reste (avec infobulle). Le libellé est court (« Voir la carte ») mais sur
/// un téléphone très étroit, à côté de « Filtres » + « Filtres carte », il
/// poussait la barre à défiler pour rien.
///
/// **Forme : un interrupteur, pas une coche.** L'ancien dessin (icône +
/// libellé + un ✓ quand actif) demandait de lire le contenu pour savoir
/// l'état ; une pilule qui glisse (même langage que [ThemeModeToggle],
/// `theme_mode_toggle.dart`) se lit d'un coup d'œil, allumé/éteint, sans
/// texte. La pastille est purement représentative — le geste appartient au
/// bouton entier ([InkWell] sur toute la pilule) : la doubler d'un
/// [GestureDetector] propre créerait deux zones de tap qui se disputent
/// l'événement.
class MapModeToggle extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;

  /// Libellé déplié. Modifiable pour un contexte plus étroit.
  final String label;

  static const double _seuilCompact = 420;

  const MapModeToggle({
    super.key,
    required this.selected,
    required this.onTap,
    this.label = 'Voir la carte',
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primary : AppColors.onSurfaceVariant;
    // On se fie à la largeur de l'écran : le bouton vit dans une barre qui
    // défile horizontalement, où la contrainte locale est infinie et ne
    // renseignerait donc sur rien.
    final compact = MediaQuery.sizeOf(context).width < _seuilCompact;
    final aide = selected
        ? 'Revenir à la liste des annonces'
        : 'Voir les annonces sur une carte';

    return Semantics(
      button: true,
      toggled: selected,
      label: label,
      child: Tooltip(
        message: aide,
        child: Material(
          color: selected
              ? AppColors.primaryFixed
              : AppColors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.borderFull,
            side: BorderSide(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.55)
                  : AppColors.outlineVariant,
            ),
          ),
          elevation: AppTheme.raisedButtonElevation,
          shadowColor: AppTheme.raisedButtonShadowColor,
          child: InkWell(
            borderRadius: AppRadius.borderFull,
            onTap: onTap,
            child: Container(
              // Cible tactile : 44 px (Apple HIG / WCAG 2.5.5), y compris en
              // mode icône seule où le bouton devient carré. Même padding que
              // `FilterButton`/`_BienTypeToggleButton` (horizontal md, vertical
              // 10) : la cible tactile vient de cette contrainte, pas d'un
              // contenu plus haut — sinon le bouton grossirait à côté des
              // autres de la même barre.
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? AppSpacing.sm : AppSpacing.md,
                vertical: 10,
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? Icons.map : Icons.map_outlined,
                    size: 20,
                    color: fg,
                  ),
                  if (!compact) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.labelMd.copyWith(
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ],
                  const SizedBox(width: AppSpacing.xs),
                  // Hauteur bridée à 20 (celle de l'icône/du texte à côté) :
                  // le `Switch` Material a une hauteur intrinsèque de ~40 px
                  // même réduit — sans ce cadre, le bouton devenait plus haut
                  // que « Filtres » et « Filtres carte » à côté de lui.
                  IgnorePointer(
                    // Le switch ne reçoit jamais le tap lui-même (voir la doc
                    // de la classe) : il ne fait qu'afficher `selected`.
                    child: SizedBox(
                      width: 32,
                      height: 20,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: Switch(
                          value: selected,
                          onChanged: (_) {},
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          activeThumbColor: AppColors.onPrimary,
                          activeTrackColor: AppColors.primary,
                          inactiveThumbColor: AppColors.surfaceContainerLowest,
                          inactiveTrackColor: AppColors.outlineVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
