import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Frise « du contact au bail » : Contact → Visite (facultative) → EDL
/// d'entrée → Bail signé → Échéances.
///
/// L'état de chaque étape vient de [computeParcours] (logique pure). Le widget
/// ne fait que le rendre :
///  - **horizontal** à partir de [breakpoint] px de large **réelle**
///    (`LayoutBuilder`, pas la fenêtre : la sidebar mange de la place) ;
///  - **vertical** en dessous ;
///  - [compact] : pastilles seules (+ libellés si la place le permet), pour
///    les lignes de liste.
///
/// Une étape est cliquable quand l'hôte fournit une destination dans [onTap]
/// (cible tactile ≥ 44 px). L'étape courante est mise en avant (anneau + gras).
class ParcoursStepper extends StatelessWidget {
  final List<EtapeParcours> etapes;
  final ParcoursEtape? courante;
  final bool compact;

  /// Destination par étape ; absente = étape non cliquable.
  final Map<ParcoursEtape, VoidCallback> onTap;

  /// Largeur à partir de laquelle la frise passe en horizontal.
  final double breakpoint;

  const ParcoursStepper({
    super.key,
    required this.etapes,
    this.courante,
    this.compact = false,
    this.onTap = const {},
    this.breakpoint = 700,
  });

  /// Raccourci depuis un [ParcoursResume].
  ParcoursStepper.resume(
    ParcoursResume resume, {
    Key? key,
    bool compact = false,
    Map<ParcoursEtape, VoidCallback> onTap = const {},
    double breakpoint = 700,
  }) : this(
         key: key,
         etapes: resume.etapes,
         courante: resume.courante,
         compact: compact,
         onTap: onTap,
         breakpoint: breakpoint,
       );

  static IconData iconFor(ParcoursEtape e) => switch (e) {
    ParcoursEtape.contact => Icons.chat_bubble_outline,
    ParcoursEtape.visite => Icons.event_outlined,
    ParcoursEtape.edlEntree => Icons.assignment_outlined,
    ParcoursEtape.bail => Icons.draw_outlined,
    ParcoursEtape.echeances => Icons.euro,
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cns) {
        final w = cns.hasBoundedWidth ? cns.maxWidth : breakpoint;
        if (compact) {
          return KeyedSubtree(
            key: const ValueKey('parcours-compact'),
            child: _borne(_horizontal(showLabels: w >= 480, compact: true)),
          );
        }
        if (w >= breakpoint) {
          return KeyedSubtree(
            key: const ValueKey('parcours-horizontal'),
            child: _borne(_horizontal(showLabels: true, compact: false)),
          );
        }
        return KeyedSubtree(
          key: const ValueKey('parcours-vertical'),
          child: _vertical(),
        );
      },
    );
  }

  // ── Horizontal ─────────────────────────────────────────────────────────────

  /// Largeur maximale de la frise horizontale : au-delà, les 5 étapes
  /// s'écartaient de ~280 px avec des vides entre elles.
  static const double maxWidth = 720;

  /// Plafonne la largeur et aligne la frise à gauche (comme le texte au-dessus).
  Widget _borne(Widget child) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );

  Widget _horizontal({required bool showLabels, required bool compact}) {
    final dot = compact ? 28.0 : 40.0;
    // Hauteur FIXE de la ligne des marqueurs : une pastille cliquable occupe une
    // cible tactile de 44 px, une pastille inerte seulement `dot` — sans cette
    // hauteur commune, les premières étapes (cliquables) étaient décalées de
    // quelques pixels par rapport aux suivantes, et le connecteur « sautait ».
    final markerH = compact ? 44.0 : dot;
    final children = <Widget>[];
    for (var i = 0; i < etapes.length; i++) {
      final e = etapes[i];
      children.add(
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: markerH,
                child: Row(
                  children: [
                    Expanded(
                      child: i == 0
                          ? const SizedBox.shrink()
                          : _connector(etapes[i - 1].etat, e.etat),
                    ),
                    _EtapeDot(
                      e: e,
                      size: dot,
                      current: e.etape == courante,
                      onTap: onTap[e.etape],
                      compact: compact,
                    ),
                    Expanded(
                      child: i == etapes.length - 1
                          ? const SizedBox.shrink()
                          : _connector(e.etat, etapes[i + 1].etat),
                    ),
                  ],
                ),
              ),
              if (showLabels) ...[
                const SizedBox(height: AppSpacing.xs),
                _labels(e, centered: true, compact: compact),
              ],
            ],
          ),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  /// Trait entre deux pastilles : plein (couleur « fait ») si l'étape
  /// précédente est faite, sinon neutre.
  Widget _connector(EtapeEtat avant, EtapeEtat apres) {
    final fait = avant == EtapeEtat.fait;
    return Container(
      height: 2,
      color: fait ? AppColors.success : AppColors.outlineVariant,
    );
  }

  // ── Vertical ───────────────────────────────────────────────────────────────

  Widget _vertical() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < etapes.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 44,
                  child: Column(
                    children: [
                      _EtapeDot(
                        e: etapes[i],
                        size: 36,
                        current: etapes[i].etape == courante,
                        onTap: onTap[etapes[i].etape],
                        compact: false,
                      ),
                      if (i < etapes.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: etapes[i].etat == EtapeEtat.fait
                                ? AppColors.success
                                : AppColors.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 6,
                      bottom: i < etapes.length - 1 ? AppSpacing.md : 0,
                    ),
                    child: _labels(
                      etapes[i],
                      centered: false,
                      compact: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _labels(
    EtapeParcours e, {
    required bool centered,
    required bool compact,
  }) {
    final current = e.etape == courante;
    final align = centered ? TextAlign.center : TextAlign.start;
    // Jamais sous 11 px (le libellé compact était illisible) et toujours une
    // couleur de texte à contraste AA (onSurface / onSurfaceVariant).
    final base = compact ? AppTypography.labelSm : AppTypography.labelMd;
    final style = base.copyWith(
      fontSize: math.max(11, base.fontSize ?? 12),
      color: e.etat == EtapeEtat.aFaire || e.etat == EtapeEtat.facultative
          ? AppColors.onSurfaceVariant
          : AppColors.onSurface,
      fontWeight: current ? FontWeight.w700 : FontWeight.w500,
    );
    final etatColor = switch (e.etat) {
      EtapeEtat.fait => AppColors.success,
      EtapeEtat.bloque => AppColors.error,
      EtapeEtat.enCours => AppColors.primary,
      _ => AppColors.onSurfaceVariant,
    };
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          e.etape.label,
          textAlign: align,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
        if (!compact)
          Text(
            e.etat.label,
            textAlign: align,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelSm.copyWith(color: etatColor),
          ),
      ],
    );
  }
}

/// Pastille ronde d'une étape (icône + couleur selon l'état).
class _EtapeDot extends StatelessWidget {
  final EtapeParcours e;
  final double size;
  final bool current;
  final bool compact;
  final VoidCallback? onTap;

  const _EtapeDot({
    required this.e,
    required this.size,
    required this.current,
    required this.compact,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (e.etat) {
      EtapeEtat.fait => (
        AppColors.success,
        AppColors.onSuccess,
        Icons.check,
      ),
      EtapeEtat.enCours => (
        AppColors.primary,
        AppColors.onPrimary,
        ParcoursStepper.iconFor(e.etape),
      ),
      EtapeEtat.bloque => (
        AppColors.error,
        AppColors.onError,
        Icons.priority_high,
      ),
      EtapeEtat.aFaire || EtapeEtat.facultative => (
        AppColors.surfaceContainerHigh,
        AppColors.onSurfaceVariant,
        ParcoursStepper.iconFor(e.etape),
      ),
    };
    final facultative = e.etat == EtapeEtat.facultative;

    final disc = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
          color: current
              ? AppColors.primary
              : (e.etat == EtapeEtat.aFaire || facultative)
              ? AppColors.outlineVariant
              : bg,
          width: current ? 3 : 1,
        ),
      ),
      child: Icon(icon, size: size * 0.5, color: fg),
    );

    final label = '${e.etape.label} : ${e.etat.label.toLowerCase()}'
        '${current ? ' (étape en cours)' : ''}';

    Widget child = Semantics(
      label: label,
      button: onTap != null,
      excludeSemantics: true,
      child: Tooltip(message: label, child: disc),
    );

    if (onTap != null) {
      // Cible tactile ≥ 44 px même quand la pastille est plus petite.
      child = InkWell(
        key: ValueKey('parcours-etape-${e.etape.name}'),
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 44,
            minHeight: compact ? 44 : size,
          ),
          child: Center(child: child),
        ),
      );
    } else {
      child = KeyedSubtree(
        key: ValueKey('parcours-etape-${e.etape.name}'),
        child: child,
      );
    }
    return Material(type: MaterialType.transparency, child: child);
  }
}

/// Bloc standard « frise + prochaine étape + bouton » d'une ligne de parcours,
/// utilisé par les tableaux de bord locataire et propriétaire.
class ParcoursRowCard extends StatelessWidget {
  final String? titre;
  final String lieu;
  final ParcoursResume resume;
  final bool compact;

  /// Clic sur le bouton d'action de la ligne.
  final VoidCallback? onAction;

  /// Destinations par étape (cliquables sur la frise).
  final Map<ParcoursEtape, VoidCallback> onEtapeTap;

  const ParcoursRowCard({
    super.key,
    this.titre,
    required this.lieu,
    required this.resume,
    this.compact = false,
    this.onAction,
    this.onEtapeTap = const {},
  });

  @override
  Widget build(BuildContext context) {
    final bloque = resume.aUnBlocage;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(
          color: bloque ? AppColors.error : AppColors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titre != null)
            Text(
              titre!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyLg.copyWith(fontWeight: FontWeight.w700),
            ),
          Text(
            lieu,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ParcoursStepper.resume(resume, compact: compact, onTap: onEtapeTap),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, cns) {
              final texte = Text(
                resume.prochaine,
                style: AppTypography.bodyMd.copyWith(
                  color: bloque ? AppColors.error : AppColors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              );
              final bouton = (onAction != null && resume.actionLabel != null)
                  ? AppButton.primary(
                      label: resume.actionLabel!,
                      onPressed: onAction,
                      size: AppButtonSize.compact,
                    )
                  : null;
              if (bouton == null) return texte;
              if (cns.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [texte, bouton],
                );
              }
              return Row(
                children: [
                  Expanded(child: texte),
                  const SizedBox(width: AppSpacing.sm),
                  bouton,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
