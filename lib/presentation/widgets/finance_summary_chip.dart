import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:intl/intl.dart';

/// Carte de synthèse **cliquable** des écrans Finances (« À payer », « Reçu »,
/// « En retard »…) : un montant + un libellé qui servent aussi de **filtre**.
///
/// Accessible au clavier et aux lecteurs d'écran (audit M1) :
///  * `InkWell` → focusable avec Tab, activable par Entrée / Espace ;
///  * `Semantics(button, selected)` → « bouton, sélectionné » annoncé ;
///  * anneau de focus visible (bordure plus épaisse en couleur d'action) ;
///  * [onTap] null → simple carte d'information (pas annoncée comme bouton).
class FinanceSummaryChip extends StatefulWidget {
  final String label;
  final double amount;

  /// Légende sous le montant (ex. « 3 échéances »). Optionnelle.
  final String? caption;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  /// Largeur de la carte. Défaut : s'adapte au contenu (min 150, max 260).
  final BoxConstraints constraints;

  const FinanceSummaryChip({
    super.key,
    required this.label,
    required this.amount,
    required this.color,
    required this.selected,
    this.caption,
    this.onTap,
    this.constraints = const BoxConstraints(minWidth: 150, maxWidth: 260),
  });

  static final _fmt = NumberFormat.currency(
    locale: 'fr_FR',
    symbol: '€',
    decimalDigits: 2,
  );

  @override
  State<FinanceSummaryChip> createState() => _FinanceSummaryChipState();
}

class _FinanceSummaryChipState extends State<FinanceSummaryChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final interactive = w.onTap != null;
    final borderColor = _focused
        ? AppColors.primary
        : (w.selected ? w.color : AppColors.outlineVariant);
    final borderWidth = (_focused || w.selected) ? 2.0 : 1.0;
    final shape = RoundedRectangleBorder(
      borderRadius: AppRadius.borderMd,
      side: BorderSide(color: borderColor, width: borderWidth),
    );

    return Semantics(
      container: true,
      button: interactive,
      focusable: interactive,
      focused: interactive ? _focused : null,
      selected: interactive ? w.selected : null,
      // Le libellé lu = « À payer, 450,00 € » (et la légende).
      label: [
        w.label,
        FinanceSummaryChip._fmt.format(w.amount),
        if (w.caption != null) w.caption!,
      ].join(', '),
      excludeSemantics: true,
      onTap: w.onTap,
      child: Material(
        color: w.selected
            ? w.color.withValues(alpha: 0.12)
            : AppColors.surfaceContainerLowest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        animationDuration: const Duration(milliseconds: 150),
        child: InkWell(
          onTap: w.onTap,
          onFocusChange: (f) => setState(() => _focused = f),
          customBorder: shape,
          child: ConstrainedBox(
            constraints: w.constraints,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    w.label,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    FinanceSummaryChip._fmt.format(w.amount),
                    style: AppTypography.dataMd.copyWith(
                      color: w.color,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  if (w.caption != null)
                    Text(
                      w.caption!,
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
