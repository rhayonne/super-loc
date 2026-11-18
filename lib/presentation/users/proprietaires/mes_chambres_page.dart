import 'package:carousel_slider/carousel_slider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/public_photo.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';
import 'package:habitafrance/presentation/widgets/permission_gate.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

class MesChambresPage extends StatefulWidget {
  final ValueChanged<ChambreModel> onModifier;
  final VoidCallback onCreerChambre;

  const MesChambresPage({
    super.key,
    required this.onModifier,
    required this.onCreerChambre,
  });

  @override
  State<MesChambresPage> createState() => _MesChambresPageState();
}

class _MesChambresPageState extends State<MesChambresPage>
    with RealtimeRefreshMixin {
  late Future<List<_Group>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void onRealtimeChange() => _reload();

  Future<List<_Group>> _load() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return [];
    final immeubles = await ImmeublesDatasource.listByOwner(ownerId);
    final ids = immeubles.map((i) => i.id).toList();
    final allChambres = await ChambresDatasource.listByImmeubles(ids);

    final map = <int, List<ChambreModel>>{};
    for (final c in allChambres) {
      map.putIfAbsent(c.immeubleId, () => []).add(c);
    }

    // Date de libération des chambres louées (« Libre à partir du … ») —
    // best-effort : sans elle, le badge dit simplement « Louée ».
    var dispoMap = const <int, ChambreDisponibiliteModel>{};
    try {
      dispoMap = await ChambresDatasource.disponibiliteByIds(
        allChambres.map((c) => c.id).toList(),
      );
    } catch (_) {
      // On garde la page utilisable : le statut vient alors de `est_loue`.
    }

    return immeubles
        .where((i) => (map[i.id]?.isNotEmpty ?? false))
        .map(
          (i) => _Group(
            immeuble: i,
            chambres: map[i.id]!,
            dispoMap: dispoMap,
          ),
        )
        .toList();
  }

  void _reload() {
    final f = _load();
    setState(() { _future = f; });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_Group>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppTopBar(title: 'Mes Chambres'),
              Expanded(
                child: AppErrorState(
                  error: snapshot.error!,
                  title: 'Impossible de charger vos chambres.',
                  onRetry: _reload,
                ),
              ),
            ],
          );
        }
        final groups = snapshot.data!;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTopBar(
              title: 'Mes Chambres',
              trailing: PermissionGate(
                permission: Perm.chambresCreate,
                child: AppButton.primary(
                  icon: Icons.add,
                  label: 'Ajouter',
                  onPressed: widget.onCreerChambre,
                ),
              ),
            ),
            Expanded(
              child: groups.isEmpty
                  ? AppEmptyState(
                      icon: Icons.bed_outlined,
                      title: 'Aucune chambre enregistrée',
                      message: 'Une chambre est ce que vous louez : ajoutez-la '
                          'à l\'un de vos immeubles pour la publier.',
                      action: PermissionGate(
                        permission: Perm.chambresCreate,
                        child: AppButton.primary(
                          icon: Icons.add,
                          label: 'Ajouter une chambre',
                          onPressed: widget.onCreerChambre,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      itemCount: groups.length,
                      itemBuilder: (context, i) => _ImmeubleGroup(
                        group: groups[i],
                        onModifier: widget.onModifier,
                        onReload: _reload,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ImmeubleGroup extends StatelessWidget {
  final _Group group;
  final ValueChanged<ChambreModel> onModifier;
  final VoidCallback onReload;

  const _ImmeubleGroup({
    required this.group,
    required this.onModifier,
    required this.onReload,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête du groupe (nom de l'immeuble)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.primaryFixed,
                    borderRadius: AppRadius.borderSm,
                  ),
                  child: Icon(
                    Icons.apartment,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    group.immeuble.name,
                    style: AppTypography.titleLg,
                  ),
                ),
                if (!group.immeuble.isActive)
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
          ),
          const Divider(height: 1),
          // Grille de chambres
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth < 480
                    ? 1
                    : constraints.maxWidth < 800
                    ? 2
                    : 3;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: AppSpacing.md,
                    mainAxisSpacing: AppSpacing.md,
                    childAspectRatio: 1.05,
                  ),
                  itemCount: group.chambres.length,
                  itemBuilder: (context, i) => _ChambreCard(
                    chambre: group.chambres[i],
                    disponibilite: group.dispoMap[group.chambres[i].id],
                    onModifier: () => onModifier(group.chambres[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ChambreCard extends StatefulWidget {
  final ChambreModel chambre;
  final ChambreDisponibiliteModel? disponibilite;
  final VoidCallback onModifier;

  const _ChambreCard({
    required this.chambre,
    required this.onModifier,
    this.disponibilite,
  });

  @override
  State<_ChambreCard> createState() => _ChambreCardState();
}

class _ChambreCardState extends State<_ChambreCard> {
  int _currentPhoto = 0;
  final CarouselSliderController _carouselCtrl = CarouselSliderController();

  /// Retorna as fotos ordenadas com a foto principal primeiro.
  List<String> get _photos {
    final c = widget.chambre;
    if (c.mainPhoto == null || !c.roomPhotos.contains(c.mainPhoto)) {
      return c.roomPhotos;
    }
    return [c.mainPhoto!, ...c.roomPhotos.where((p) => p != c.mainPhoto)];
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    final chambre = widget.chambre;

    return Container(
      decoration: BoxDecoration(
        color: chambre.isActive
            ? AppColors.surfaceContainerLowest
            : AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderLg,
        border: Border.all(
          color: chambre.isActive
              ? AppColors.outlineVariant
              : AppColors.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Carrossel de fotos
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(AppRadius.lg),
                topRight: Radius.circular(AppRadius.lg),
              ),
              child: photos.isEmpty
                  ? const _PhotoPlaceholder()
                  : Stack(
                      children: [
                        CarouselSlider(
                          carouselController: _carouselCtrl,
                          options: CarouselOptions(
                            height: double.infinity,
                            viewportFraction: 1.0,
                            enableInfiniteScroll: photos.length > 1,
                            autoPlay: false,
                            onPageChanged: (idx, _) =>
                                setState(() => _currentPhoto = idx),
                          ),
                          items: photos
                              .map(
                                // Remplit toute la diapositive (sinon fines
                                // bandes du fond si la photo est plus
                                // panoramique que le cadre).
                                (url) => SizedBox.expand(
                                  child: PublicPhoto(
                                    url: url,
                                    width: double.infinity,
                                    height: double.infinity,
                                    errorWidget: (_) =>
                                        const _PhotoPlaceholder(),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                        // Indicadores de página
                        if (photos.length > 1)
                          Positioned(
                            bottom: 6,
                            left: 0,
                            right: 0,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(
                                photos.length,
                                (i) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  width: _currentPhoto == i ? 12 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: _currentPhoto == i
                                        ? Colors.white
                                        : Colors.white54,
                                    borderRadius: AppRadius.borderFull,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // Setas de navegação
                        if (photos.length > 1) ...[
                          Positioned(
                            left: 4,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: PhotoArrowButton(
                                icon: Icons.chevron_left,
                                tooltip: 'Photo précédente',
                                onTap: () => _carouselCtrl.previousPage(),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 4,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: PhotoArrowButton(
                                icon: Icons.chevron_right,
                                tooltip: 'Photo suivante',
                                onTap: () => _carouselCtrl.nextPage(),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
          // Infos + botão
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        chambre.roomName,
                        style: AppTypography.labelMd,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!chambre.isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.errorContainer,
                          borderRadius: AppRadius.borderFull,
                        ),
                        child: Text(
                          'Off',
                          style: AppTypography.labelSm.copyWith(
                            color: AppColors.onErrorContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                if (chambre.m2 != null)
                  Text(
                    '${chambre.m2!.toStringAsFixed(0)} m²',
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 2),
                // Loyer + statut de location (Louée / Libre), sous la surface.
                Row(
                  children: [
                    Expanded(
                      child: hasLoyer(chambre.prixLoyer)
                          ? LoyerText(
                              prix: chambre.prixLoyer,
                              style: AppTypography.dataSm,
                            )
                          : Text(
                              'Loyer non renseigné',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.labelSm.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _StatutBadge(
                      louee: !chambreEstDisponible(
                        widget.disponibilite,
                        chambre,
                      ),
                      // Infobulle : la date de libération quand elle est
                      // connue (« Libre à partir du … »).
                      detail: widget.disponibilite?.dateLibre != null
                          ? loueeLabel(widget.disponibilite)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                PermissionGate(
                  permission: Perm.chambresEdit,
                  child: AppButton.edit(
                    size: AppButtonSize.small,
                    label: 'Modifier',
                    fullWidth: true,
                    onPressed: widget.onModifier,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Statut de location d'une chambre : « Louée » (neutre) ou « Libre »
/// (succès). [detail] (date de libération) passe en infobulle — la carte est
/// trop étroite pour l'écrire en clair sur 3 colonnes.
class _StatutBadge extends StatelessWidget {
  final bool louee;
  final String? detail;
  const _StatutBadge({required this.louee, this.detail});

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
      decoration: BoxDecoration(
        color: louee
            ? AppColors.surfaceContainerHigh
            : AppColors.successContainer,
        borderRadius: AppRadius.borderFull,
      ),
      child: Text(
        louee ? 'Louée' : 'Libre',
        maxLines: 1,
        style: AppTypography.labelSm.copyWith(
          color: louee ? AppColors.onSurface : AppColors.onSuccessContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    if (!louee || detail == null) return badge;
    return Tooltip(message: detail!, child: badge);
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.surfaceContainerLow,
    child: Center(
      child: Icon(Icons.bed_outlined, size: 32, color: AppColors.outline),
    ),
  );
}

/// Flèche de défilement posée SUR une photo de carte. Disque visuel de 28 px,
/// mais **zone tactile de 44 px** (WCAG 2.5.5 / Apple HIG), avec infobulle et
/// libellé pour les lecteurs d'écran. Le véu sombre + icône blanche est une
/// exception assumée : le fond est une photo, pas une surface du thème.
@visibleForTesting
class PhotoArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const PhotoArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    onTap: onTap,
    excludeSemantics: true,
    child: Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
          ),
        ),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────

class _Group {
  final ImmeublesModel immeuble;
  final List<ChambreModel> chambres;
  final Map<int, ChambreDisponibiliteModel> dispoMap;
  _Group({
    required this.immeuble,
    required this.chambres,
    this.dispoMap = const {},
  });
}
