import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/guide_progress_store.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/data/post_signature_guide.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:url_launcher/url_launcher.dart';

/// Carte « Prochaines étapes » : ce qu'il reste à faire APRÈS la signature du
/// bail (dépôt de garantie, assurance, clés, aide au logement, adresse,
/// première quittance), avec un délai relatif (J-7, J-0…) tiré des dates du
/// bail.
///
/// - Les items **déductibles** (dépôt reçu, clés remises, 1er loyer payé) sont
///   cochés par les données et non modifiables.
/// - Les autres se cochent à la main ; le choix est gardé **sur l'appareil**
///   ([GuideProgressStore]).
/// - La carte **disparaît** quand tout est fait, ou
///   [kGuideExpiryDays] jours après la date clé du bail.
/// - [viewerRole] = `proprietaire` → version résumée « Suivi » (4 items).
///
/// Le texte est une aide à l'organisation, **pas un conseil juridique**.
class ProchainesEtapesCard extends StatefulWidget {
  final EtatDesLieuxModel edl;
  final List<RecetteModel> recettes;
  final String viewerRole;

  /// Instant de référence (tests) ; défaut = maintenant.
  final DateTime? now;

  /// Remplace l'ouverture d'un lien externe (tests).
  final Future<void> Function(Uri url)? onOpenUrl;

  /// Sous-titre (ex. locataire · lieu) pour distinguer plusieurs cartes.
  final String? contexte;

  const ProchainesEtapesCard({
    super.key,
    required this.edl,
    required this.recettes,
    this.viewerRole = kRoleLocataire,
    this.now,
    this.onOpenUrl,
    this.contexte,
  });

  @override
  State<ProchainesEtapesCard> createState() => _ProchainesEtapesCardState();
}

class _ProchainesEtapesCardState extends State<ProchainesEtapesCard> {
  Set<GuideKind> _marques = <GuideKind>{};
  bool _loaded = false;

  bool get _locataire => widget.viewerRole == kRoleLocataire;

  @override
  void initState() {
    super.initState();
    _loadMarques();
  }

  @override
  void didUpdateWidget(ProchainesEtapesCard old) {
    super.didUpdateWidget(old);
    if (old.edl.id != widget.edl.id || old.viewerRole != widget.viewerRole) {
      _loadMarques();
    }
  }

  Future<void> _loadMarques() async {
    final m = await GuideProgressStore.load(widget.viewerRole, widget.edl.id);
    if (!mounted) return;
    setState(() {
      _marques = m;
      _loaded = true;
    });
  }

  Future<void> _toggle(GuideKind k) async {
    final next = {..._marques};
    if (!next.remove(k)) next.add(k);
    setState(() => _marques = next);
    await GuideProgressStore.save(widget.viewerRole, widget.edl.id, next);
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    try {
      if (widget.onOpenUrl != null) {
        await widget.onOpenUrl!(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Impossible d'ouvrir le lien.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final guide = guideFromEdl(
      edl: widget.edl,
      recettes: widget.recettes,
      viewerRole: widget.viewerRole,
      now: widget.now ?? DateTime.now(),
      marques: _marques,
    );
    // Rien à dire / tout est fait / guide périmé : la carte s'efface.
    if (!guide.visible) return const SizedBox.shrink();

    final total = guide.items.length;
    return Container(
      key: const ValueKey('prochaines-etapes'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_available_outlined, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  _locataire ? 'Prochaines étapes' : 'Suivi après signature',
                  style: AppTypography.titleLg,
                ),
              ),
              Text(
                '${guide.nbFaits}/$total',
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (widget.contexte != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                widget.contexte!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: AppRadius.borderFull,
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : guide.nbFaits / total,
              minHeight: 6,
              backgroundColor: AppColors.surfaceContainerHigh,
              color: AppColors.success,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final item in guide.items) ...[
            _GuideRow(
              item: item,
              onToggle: item.deduit ? null : () => _toggle(item.kind),
              onOpenUrl: item.infoUrl == null ? null : () => _open(item.infoUrl!),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            "Aide à l'organisation fournie à titre indicatif : elle ne "
            "constitue pas un conseil juridique.",
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideRow extends StatelessWidget {
  final GuideItem item;
  final VoidCallback? onToggle;
  final VoidCallback? onOpenUrl;

  const _GuideRow({required this.item, this.onToggle, this.onOpenUrl});

  @override
  Widget build(BuildContext context) {
    final fait = item.fait;
    final (chipBg, chipFg) = switch (item.urgence) {
      GuideUrgence.retard => (AppColors.errorContainer, AppColors.onErrorContainer),
      GuideUrgence.proche => (
        AppColors.tertiaryFixed,
        AppColors.onTertiaryFixedVariant,
      ),
      _ => (AppColors.surfaceContainerHigh, AppColors.onSurfaceVariant),
    };

    final leading = item.deduit
        ? SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              fait ? Icons.check_circle : Icons.radio_button_unchecked,
              color: fait ? AppColors.success : AppColors.outline,
              semanticLabel: fait ? 'Fait' : 'À faire',
            ),
          )
        : SizedBox(
            width: 44,
            height: 44,
            child: Checkbox(
              key: ValueKey('guide-check-${item.kind.name}'),
              value: fait,
              onChanged: (_) => onToggle?.call(),
            ),
          );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        leading,
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: AppTypography.bodyMd.copyWith(
                    fontWeight: FontWeight.w600,
                    decoration: fait ? TextDecoration.lineThrough : null,
                    color: fait ? AppColors.onSurfaceVariant : null,
                  ),
                ),
                Text(
                  item.detail,
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                if (item.infoLabel != null && onOpenUrl != null)
                  InkWell(
                    key: ValueKey('guide-link-${item.kind.name}'),
                    onTap: onOpenUrl,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 32),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          item.infoLabel!,
                          style: AppTypography.labelMd.copyWith(
                            color: AppColors.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (item.relatif != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Container(
            key: ValueKey('guide-j-${item.kind.name}'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: chipBg,
              borderRadius: AppRadius.borderFull,
            ),
            child: Text(
              item.relatif!,
              style: AppTypography.labelSm.copyWith(
                color: chipFg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
