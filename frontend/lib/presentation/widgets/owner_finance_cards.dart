import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/finances_summary.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Deux cartouches financiers du tableau de bord du propriétaire :
/// **« En retard »** et **« À recevoir ce mois-ci »**, chacun cliquable vers
/// Finances › Recettes. Calculés sur des données déjà chargées (aucune requête
/// propre) avec les mêmes règles que « Finances › Vue générale ».
///
/// Masqués tant qu'il n'existe aucune échéance : un « 0,00 € » sur un compte
/// sans bail signé n'informerait de rien.
class OwnerFinanceCards extends StatelessWidget {
  final List<RecetteModel> recettes;
  final VoidCallback? onVoirRecettes;

  /// Date de référence (injectable pour les tests).
  final DateTime? today;

  const OwnerFinanceCards({
    super.key,
    required this.recettes,
    this.onVoirRecettes,
    this.today,
  });

  static final _fmt = NumberFormat.currency(
    locale: 'fr_FR',
    symbol: '€',
    decimalDigits: 2,
  );

  static String _plural(int n) => n == 1 ? '1 échéance' : '$n échéances';

  @override
  Widget build(BuildContext context) {
    if (recettes.isEmpty) return const SizedBox.shrink();
    final now = today ?? DateTime.now();
    final s = FinancesSummary.compute(recettes, today: now);
    final mois = aRecevoirCeMois(recettes, today: now);
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        _FinanceCard(
          key: const Key('carte_dashboard_retard'),
          label: 'En retard',
          montant: s.enRetard,
          detail: s.enRetardCount == 0
              ? 'Aucun retard'
              : _plural(s.enRetardCount),
          color: s.enRetardCount == 0 ? AppColors.success : AppColors.error,
          icon: Icons.warning_amber_outlined,
          onTap: onVoirRecettes,
        ),
        _FinanceCard(
          key: const Key('carte_dashboard_mois'),
          label: 'À recevoir ce mois-ci',
          montant: mois.montant,
          detail: mois.count == 0 ? 'Rien à venir' : _plural(mois.count),
          color: AppColors.primary,
          icon: Icons.event_outlined,
          onTap: onVoirRecettes,
        ),
      ],
    );
  }
}

class _FinanceCard extends StatelessWidget {
  final String label;
  final double montant;
  final String detail;
  final Color color;
  final IconData icon;
  final VoidCallback? onTap;

  const _FinanceCard({
    super.key,
    required this.label,
    required this.montant,
    required this.detail,
    required this.color,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: AppRadius.borderLg,
      side: BorderSide(color: AppColors.outlineVariant),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label:
          '$label, ${OwnerFinanceCards._fmt.format(montant)}, $detail'
          '${onTap != null ? ', ouvrir les recettes' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: AppColors.surfaceContainerLowest,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 260),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          label,
                          style: AppTypography.labelMd.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    OwnerFinanceCards._fmt.format(montant),
                    style: AppTypography.titleLg.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    detail,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Voir les recettes',
                          style: AppTypography.labelSm.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.arrow_forward,
                          size: 14,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
