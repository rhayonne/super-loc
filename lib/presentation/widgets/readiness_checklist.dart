import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Un élément de la checklist « prêt à louer » : un prérequis, son état (fait ou
/// non) et, s'il n'est pas fait, une action pour le résoudre (lien/bouton).
class ChecklistItem {
  final String label;
  final String? hint;
  final bool done;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Libellé du bouton principal du tableau de bord quand cet élément est le
  /// premier manquant (décrit la **destination réelle** : « Compléter mon
  /// profil », « Créer ma signature »…). Défaut : [label].
  final String? ctaLabel;

  /// Élément **non bloquant** (recommandé, jamais exigé) : n'entre ni dans le
  /// compteur « n/N », ni dans la barre de progression, ni dans « Tout est
  /// prêt ». Il reste visible, marqué « Facultatif », tant qu'il n'est pas fait.
  final bool optional;

  const ChecklistItem({
    required this.label,
    required this.done,
    this.hint,
    this.actionLabel,
    this.onAction,
    this.ctaLabel,
    this.optional = false,
  });
}

/// Éléments **obligatoires** non faits (ceux qui comptent pour « à jour »).
List<ChecklistItem> missingRequired(Iterable<ChecklistItem> items) =>
    items.where((i) => !i.optional && !i.done).toList();

/// Carte « Conditions pour louer » : liste de prérequis avec une barre de
/// progression et, pour chaque élément manquant, un lien direct pour le résoudre
/// (compléter le profil, créer une signature, ajouter un garant…).
///
/// Réutilisée par le tableau de bord du **locataire** et du **propriétaire** —
/// chacun fournit ses propres [items].
class ReadinessChecklist extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<ChecklistItem> items;

  const ReadinessChecklist({
    super.key,
    required this.items,
    this.title = 'Conditions pour louer',
    this.subtitle =
        'Complétez ces éléments pour pouvoir louer en toute sérénité.',
  });

  @override
  Widget build(BuildContext context) {
    // Compteur et progression : seulement les éléments OBLIGATOIRES.
    final required = items.where((i) => !i.optional).toList();
    final total = required.length;
    final doneCount = required.where((i) => i.done).length;
    final allDone = doneCount == total;
    final progress = total == 0 ? 1.0 : doneCount / total;
    final optionalPending = items.any((i) => i.optional && !i.done);

    // Une fois TOUT fait (obligatoire et facultatif), la carte n'a plus rien à
    // signaler — elle disparaît. Un élément facultatif en attente la maintient
    // affichée, sans jamais bloquer ni gonfler le compteur.
    if (allDone && !optionalPending) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(
          color: allDone
              ? AppColors.success.withValues(alpha: 0.40)
              : AppColors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allDone ? Icons.verified_outlined : Icons.checklist_rtl,
                color: allDone ? AppColors.success : AppColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(title, style: AppTypography.titleLg)),
              Text(
                '$doneCount/$total',
                style: AppTypography.labelMd.copyWith(
                  color:
                      allDone ? AppColors.success : AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.outlineVariant.withValues(alpha: 0.4),
              color: allDone ? AppColors.success : AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            allDone
                ? 'Tout l\'essentiel est prêt ✓ — il reste un conseil ci-dessous.'
                : subtitle,
            style: AppTypography.bodyMd
                .copyWith(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          ...items.map((it) => _ChecklistRow(item: it)),
        ],
      ),
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  final ChecklistItem item;
  const _ChecklistRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final done = item.done;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 20,
            color: done ? AppColors.success : AppColors.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.optional && !done
                      ? '${item.label} — facultatif'
                      : item.label,
                  style: AppTypography.bodyMd.copyWith(
                    color: done ? AppColors.onSurfaceVariant : null,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (item.hint != null && !done)
                  Text(
                    item.hint!,
                    style: AppTypography.labelSm
                        .copyWith(color: AppColors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (!done && item.onAction != null)
            TextButton.icon(
              onPressed: item.onAction,
              icon: const Icon(Icons.arrow_forward, size: 16),
              iconAlignment: IconAlignment.end,
              label: Text(item.actionLabel ?? 'Résoudre'),
            ),
        ],
      ),
    );
  }
}
