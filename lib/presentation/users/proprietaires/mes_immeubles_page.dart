import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/permission_gate.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

class MesImmeublesPage extends StatefulWidget {
  final VoidCallback onAjouter;
  final ValueChanged<ImmeublesModel> onModifier;
  final void Function(ImmeublesModel immeuble, List<ChambreModel> chambres)
  onVoirDetail;

  /// Optionnel : lance la boîte de dialogue du tour guidé (bouton « ? »).
  final VoidCallback? onTourGuide;

  const MesImmeublesPage({
    super.key,
    required this.onAjouter,
    required this.onModifier,
    required this.onVoirDetail,
    this.onTourGuide,
  });

  @override
  State<MesImmeublesPage> createState() => _MesImmeublesPageState();
}

class _MesImmeublesPageState extends State<MesImmeublesPage>
    with RealtimeRefreshMixin {
  late Future<_Bundle> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void onRealtimeChange() {
    final f = _load();
    setState(() { _future = f; });
  }

  Future<_Bundle> _load() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return _Bundle(immeubles: [], chambres: []);
    final immeubles = await ImmeublesDatasource.listByOwner(ownerId);
    final ids = immeubles.map((i) => i.id).toList();
    final chambres = await ChambresDatasource.listByImmeubles(ids);
    return _Bundle(immeubles: immeubles, chambres: chambres);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Bundle>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Erreur : ${snapshot.error}'));
        }
        final bundle = snapshot.data!;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTopBar(
              title: 'Mes Propriétés',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onTourGuide != null) ...[
                    OutlinedButton.icon(
                      onPressed: widget.onTourGuide,
                      icon: const Icon(Icons.school_outlined, size: 18),
                      label: const Text('Faire tour guidé'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  PermissionGate(
                    permission: Perm.immeublesCreate,
                    child: AppButton.primary(
                      icon: Icons.add,
                      label: 'Ajouter',
                      onPressed: widget.onAjouter,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: bundle.immeubles.isEmpty
                  ? _EmptyState(onAjouter: widget.onAjouter)
                  : _Grid(
                      bundle: bundle,
                      onModifier: widget.onModifier,
                      onVoirDetail: widget.onVoirDetail,
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Grid extends StatelessWidget {
  final _Bundle bundle;
  final ValueChanged<ImmeublesModel> onModifier;
  final void Function(ImmeublesModel, List<ChambreModel>) onVoirDetail;

  const _Grid({
    required this.bundle,
    required this.onModifier,
    required this.onVoirDetail,
  });

  @override
  Widget build(BuildContext context) {
    final chambresByImmeuble = <int, List<ChambreModel>>{};
    for (final c in bundle.chambres) {
      chambresByImmeuble.putIfAbsent(c.immeubleId, () => []).add(c);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              // Nombre de colonnes pour une **largeur de carte bornée** dans
              // [minCard, maxCard] : sur grand écran on ajoute des colonnes au
              // lieu d'étirer une carte (disproportionnée) ; mais on ne crée
              // jamais une colonne qui rendrait les cartes trop étroites (le
              // `ceil` seul passait à 2 colonnes dès 421 px → cartes ~200 px,
              // cassant l'affichage sur grands téléphones).
              const minCard = 320.0;
              const maxCard = 460.0;
              final w = constraints.maxWidth;
              // Assez de colonnes pour ne pas dépasser maxCard…
              final colsForMax = (w / maxCard).ceil();
              // …mais pas plus que ce que minCard autorise (cartes ≥ 320 px).
              final colsForMin = (w / minCard).floor();
              final cols = colsForMax.clamp(1, colsForMin.clamp(1, 4)).toInt();
              // Largeur de colonne = largeur réelle disponible / nb de colonnes.
              final colWidth =
                  (constraints.maxWidth - (cols - 1) * AppSpacing.md) / cols;
              // Hauteur proportionnelle à la largeur de colonne, bornée pour ne
              // pas écraser le contenu (petits écrans) ni étirer (grands).
              final tileHeight = (colWidth * 0.80).clamp(262.0, 330.0);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: AppSpacing.md,
                  mainAxisSpacing: AppSpacing.md,
                  mainAxisExtent: tileHeight,
                ),
                itemCount: bundle.immeubles.length,
                itemBuilder: (context, index) {
                  final imm = bundle.immeubles[index];
                  final chList = chambresByImmeuble[imm.id] ?? [];
                  return _ImmeubleCard(
                    immeuble: imm,
                    chambres: chList,
                    onModifier: () => onModifier(imm),
                    onVoirDetail: () => onVoirDetail(imm, chList),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ImmeubleCard extends StatelessWidget {
  final ImmeublesModel immeuble;
  final List<ChambreModel> chambres;
  final VoidCallback onModifier;
  final VoidCallback onVoirDetail;

  const _ImmeubleCard({
    required this.immeuble,
    required this.chambres,
    required this.onModifier,
    required this.onVoirDetail,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = immeuble.address ?? immeuble.type?.typeName ?? '—';
    final totalOccupied = chambres.where((c) => !c.isActive).length;
    final totalLouees = chambres.where((c) => c.estLoue).length;
    // Photo de façade : la photo principale, sinon la première des communes.
    final facade = (immeuble.mainPhoto?.isNotEmpty ?? false)
        ? immeuble.mainPhoto
        : immeuble.commonPhotos.where((p) => p.isNotEmpty).firstOrNull;
    // Todas as chambres inativas = imóvel completamente ocupado → fundo verde
    final allOccupied =
        chambres.isNotEmpty && chambres.every((c) => !c.isActive);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: allOccupied
            ? AppColors.tertiaryFixed.withValues(alpha: 0.35)
            : immeuble.isActive
            ? AppColors.surfaceContainerLowest
            : AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderLg,
        border: Border.all(
          color: allOccupied
              ? AppColors.tertiary.withValues(alpha: 0.45)
              : immeuble.isActive
              ? AppColors.outlineVariant
              : AppColors.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête : icône + nom + badge inactif
          /* CARD IMMEUBLES*/
          Row(
            children: [
              // Vignette de façade (repli : l'icône d'immeuble).
              ClipRRect(
                borderRadius: AppRadius.borderMd,
                child: Container(
                  width: 56,
                  height: 56,
                  color: AppColors.primaryFixed,
                  child: facade != null
                      ? PublicPhoto(
                          url: facade,
                          width: 56,
                          height: 56,
                          errorWidget: (_) => Icon(
                            Icons.apartment,
                            color: AppColors.primary,
                            size: 20,
                          ),
                        )
                      : Icon(
                          Icons.apartment,
                          color: AppColors.primary,
                          size: 20,
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      immeuble.name,
                      style: AppTypography.titleLg,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: AppTypography.labelMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (immeuble.bailLocation == true)
                      Text('Location',
                          style: AppTypography.labelMd,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis)
                    else if (immeuble.bailIndividuel == true)
                      Text('Bail individuel (Colocation)',
                          style: AppTypography.labelMd,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis)
                    else
                      Text('Type de bail non défini.',
                          style: AppTypography.labelMd,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              if (allOccupied)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.tertiaryFixed,
                    borderRadius: AppRadius.borderFull,
                  ),
                  child: Text(
                    'Complet',
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onTertiaryFixedVariant,
                    ),
                  ),
                )
              else if (!immeuble.isActive)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.errorContainer,
                    borderRadius: AppRadius.borderFull,
                  ),
                  child: Text(
                    'Inactif',
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onErrorContainer,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          // Miniatures des chambres
          if (chambres.isNotEmpty)
            _ChambreThumbnailStrip(chambres: chambres)
          else
            Text(
              'Aucune chambre',
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          const Spacer(),
          // Compteur
          Text(
            '${chambres.length} chambre${chambres.length != 1 ? 's' : ''}'
            ' · $totalLouees louée${totalLouees != 1 ? 's' : ''}'
            ' · $totalOccupied désactivée${totalOccupied != 1 ? 's' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.labelMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: AppButton.primary(
                  size: AppButtonSize.compact,
                  fullWidth: true,
                  label: 'Voir détails',
                  onPressed: onVoirDetail,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PermissionGate(
                permission: Perm.immeublesEdit,
                child: Tooltip(
                  message: "Modifier l'immeuble",
                  child: AppButton.edit(
                    size: AppButtonSize.compact,
                    label: 'Édition',
                    onPressed: onModifier,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ChambreThumbnailStrip extends StatelessWidget {
  final List<ChambreModel> chambres;
  const _ChambreThumbnailStrip({required this.chambres});

  @override
  Widget build(BuildContext context) {
    final shown = chambres.take(4).toList();
    return Row(
      children: shown.map((c) {
        final photo = c.roomPhotos.isNotEmpty ? c.roomPhotos.first : null;
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Container(
            width: 41,
            height: 41,
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: AppRadius.borderSm,
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: ClipRRect(
              borderRadius: AppRadius.borderSm,
              child: photo != null
                  ? PublicPhoto(
                      url: photo,
                      errorWidget: (_) => Icon(
                        Icons.bed_outlined,
                        size: 21,
                        color: AppColors.outline,
                      ),
                    )
                  : Icon(
                      Icons.bed_outlined,
                      size: 21,
                      color: AppColors.outline,
                    ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onAjouter;
  const _EmptyState({required this.onAjouter});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.home_work_outlined,
              size: 64,
              color: AppColors.outline,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Aucun immeuble enregistré', style: AppTypography.titleLg),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Ajoutez votre premier immeuble pour commencer.',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xl),
            PermissionGate(
              permission: Perm.immeublesCreate,
              child: AppButton.primary(
                icon: Icons.add,
                label: 'Ajouter un immeuble',
                onPressed: onAjouter,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Bundle {
  final List<ImmeublesModel> immeubles;
  final List<ChambreModel> chambres;
  _Bundle({required this.immeubles, required this.chambres});
}
