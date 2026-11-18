import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/card_delete_button.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Pastille « Fourni » / « À fournir ».
class CoffreStatutPill extends StatelessWidget {
  final bool fourni;
  const CoffreStatutPill({super.key, required this.fourni});

  @override
  Widget build(BuildContext context) {
    final bg = fourni ? AppColors.successContainer : AppColors.surfaceContainerHigh;
    final fg = fourni ? AppColors.onSuccessContainer : AppColors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.borderFull),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(fourni ? Icons.check_circle_outline : Icons.radio_button_unchecked,
              size: 14, color: fg),
          const SizedBox(width: 4),
          Text(fourni ? 'Fourni' : 'À fournir',
              style: AppTypography.labelSm.copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// Une ligne du dossier : libellé + statut + fichiers + actions. Sans [onAdd] /
/// [onDelete] la ligne est en **lecture seule** (vue du bailleur).
class CoffreSlotTile extends StatelessWidget {
  final DossierSlot slot;
  final void Function(DocumentLocataire doc) onView;
  final VoidCallback? onAdd;
  final void Function(DocumentLocataire doc)? onDelete;
  final bool busy;

  const CoffreSlotTile({
    super.key,
    required this.slot,
    required this.onView,
    this.onAdd,
    this.onDelete,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final canAdd = onAdd != null && (slot.type.multiple || !slot.fourni);
    final canReplace = onAdd != null && !slot.type.multiple && slot.fourni;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                    slot.garantLabel == null
                        ? slot.type.label
                        : '${slot.type.label} — ${slot.garantLabel}',
                    style: AppTypography.labelMd,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: AppSpacing.sm),
              CoffreStatutPill(fourni: slot.fourni),
              if (canAdd || canReplace) ...[
                const SizedBox(width: AppSpacing.sm),
                AppButton.edit(
                  label: canReplace ? 'Remplacer' : 'Ajouter',
                  icon: canReplace ? Icons.swap_horiz : Icons.upload_file,
                  size: AppButtonSize.small,
                  onPressed: busy ? null : onAdd,
                ),
              ],
            ],
          ),
          for (final d in slot.docs)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                children: [
                  Icon(d.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
                      size: 18, color: AppColors.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: InkWell(
                      onTap: () => onView(d),
                      child: Text(d.nomFichier,
                          style: AppTypography.bodyMd
                              .copyWith(color: AppColors.primary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  if (onDelete != null)
                    CardDeleteButton(
                      onPressed: () {
                        if (!busy) onDelete!(d);
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
