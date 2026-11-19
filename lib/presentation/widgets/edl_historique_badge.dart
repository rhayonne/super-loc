import 'package:habitafrance/data/datasources/edl_historique.dart';
import 'package:habitafrance/data/edl_historique_logic.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Selo « Dernier état connu — EDL du JJ/MM/AAAA » d'une pièce/chambre, avec
/// « Inchangée » (1 clic) et « Réinitialiser (vierge) ». N'affiche rien si la
/// pièce n'a pas été rechargée depuis un EDL antérieur. Les actions n'écrivent
/// que dans l'EDL courant — jamais dans l'EDL source (F4).
class EdlHistoriqueBadge extends StatefulWidget {
  final int edlId;
  final HistoriqueTarget target;
  final bool readOnly;

  /// Appelé après « Réinitialiser » : l'hôte recharge sections/observations.
  final Future<void> Function()? onChanged;

  const EdlHistoriqueBadge({
    super.key,
    required this.edlId,
    required this.target,
    this.readOnly = false,
    this.onChanged,
  });

  @override
  State<EdlHistoriqueBadge> createState() => _EdlHistoriqueBadgeState();
}

class _EdlHistoriqueBadgeState extends State<EdlHistoriqueBadge> {
  HistoriqueEntry? _entry;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(EdlHistoriqueBadge old) {
    super.didUpdateWidget(old);
    if (old.edlId != widget.edlId) _load();
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final all = await EdlHistoriqueDatasource.listForEdl(
        widget.edlId,
        refresh: refresh,
      );
      if (mounted) setState(() => _entry = all[widget.target.key]);
    } catch (_) {
      // best-effort : pas de selo
    }
  }

  Future<void> _inchange() async {
    final e = _entry;
    if (e == null) return;
    setState(() => _busy = true);
    try {
      await EdlHistoriqueDatasource.markInchange(e.id);
      await _load(refresh: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final e = _entry;
    if (e == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Réinitialiser cette pièce ?'),
        content: const Text(
          "L'état repris (états d'usure, observations et photos copiées) sera "
          "effacé de cet état des lieux pour repartir d'une base vierge. "
          "L'état des lieux précédent n'est pas modifié.",
        ),
        actions: [
          AppButton.cancel(
            label: 'Annuler',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          AppButton.delete(
            label: 'Réinitialiser',
            icon: Icons.restart_alt,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await EdlHistoriqueDatasource.reset(e, widget.target);
      await _load(refresh: true);
      await widget.onChanged?.call();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userMessage(err))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _entry;
    if (e == null || e.sourceDate == null) return const SizedBox.shrink();
    final vierge = e.statut == HistoriqueStatut.vierge;
    final inchange = e.statut == HistoriqueStatut.inchange;
    final label = vierge
        ? 'Réinitialisée — repart de zéro (dernier état connu : EDL du '
              '${historiqueBadgeLabel(e.sourceDate!).split('du ').last})'
        : historiqueBadgeLabel(e.sourceDate!);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          border: Border(
            left: BorderSide(
              color: vierge ? AppColors.outline : AppColors.secondary,
              width: 3,
            ),
          ),
        ),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.history, size: 16, color: AppColors.secondary),
            Text(label, style: AppTypography.bodyMd),
            if (inchange)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_circle, size: 16, color: AppColors.success),
                  const SizedBox(width: 4),
                  Text(
                    'Inchangée',
                    style: AppTypography.bodyMd.copyWith(
                      color: AppColors.success,
                    ),
                  ),
                ],
              ),
            if (!widget.readOnly && !vierge) ...[
              if (!inchange)
                AppButton.primary(
                  label: 'Inchangée',
                  icon: Icons.check,
                  size: AppButtonSize.small,
                  isBusy: _busy,
                  onPressed: _busy ? null : _inchange,
                ),
              AppButton.cancel(
                label: 'Réinitialiser (vierge)',
                icon: Icons.restart_alt,
                size: AppButtonSize.small,
                onPressed: _busy ? null : _reset,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
