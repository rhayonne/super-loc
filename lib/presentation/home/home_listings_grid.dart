import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/chambre_charges.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/inventaire.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/presentation/chambres/chambre_card.dart';
import 'package:habitafrance/presentation/home/listings_map_view.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/presentation/immeubles/immeuble_card.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Section de résultats de l'accueil — **grille de cartes ou carte
/// géographique**, selon [showMap]. Les deux vues partent des mêmes données
/// (un seul chargement) et de la même sélection (`selectListings`), donc les
/// filtres valent des deux côtés par construction, pas par discipline.
///
/// Grille unique mélangeant « Location » (immeubles entiers, bail location) et
/// « Colocation » (chambres individuelles, bail individuel) — chaque carte
/// porte son propre badge de catégorie ([ImmeubleCard]/[ChambreCard],
/// `showTypeBadge: true`), pas de section séparée. Les deux catégories sont
/// togglables indépendamment via [showLocation]/[showColocation].
class HomeListingsGrid extends StatefulWidget {
  final ChambreFilter filter;
  final String searchQuery;
  final bool showLocation;
  final bool showColocation;

  /// true = afficher la carte à la place de la grille (« Chercher par carte »).
  final bool showMap;

  /// Clé de l'annonce à centrer/ouvrir sur la carte (« Voir sur la carte »
  /// d'une fiche détail). Transmise telle quelle à [ListingsMapView].
  final String? mapFocusKey;

  /// Points d'intérêt à superposer sur la carte (« Filtres carte »).
  /// Transmis tel quel à [ListingsMapView] ; ignoré hors mode carte.
  final Set<MapPoiCategory> activePoiCategories;

  final void Function(int chambreId)? onTapChambre;
  final void Function(int immeubleId)? onTapImmeuble;
  final ValueChanged<List<ChambreModel>>? onChambresLoaded;

  const HomeListingsGrid({
    super.key,
    required this.filter,
    this.searchQuery = '',
    this.showLocation = true,
    this.showColocation = true,
    this.showMap = false,
    this.mapFocusKey,
    this.activePoiCategories = const {},
    this.onTapChambre,
    this.onTapImmeuble,
    this.onChambresLoaded,
  });

  @override
  State<HomeListingsGrid> createState() => _HomeListingsGridState();
}

class _HomeListingsGridState extends State<HomeListingsGrid> {
  late Future<ListingsData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<ListingsData> _load() async {
    final results = await Future.wait([
      ChambresDatasource.listAll(),
      ImmeublesDatasource.listAll(),
    ]);
    final chambres = results[0] as List<ChambreModel>;
    final immeubles = results[1] as List<ImmeublesModel>;
    widget.onChambresLoaded?.call(chambres);

    final ids = chambres.map((c) => c.id).toList();
    final chargesMap = await ChambreChargesDatasource.listByChambres(ids);
    final equipMap = await InventaireDatasource.annonceLabelsByChambre(ids);
    final dispoMap = await ChambresDatasource.disponibiliteByIds(ids);

    // immeubleId → union des équipements « dans l'annonce » de ses chambres
    // actives (filtre `équipements` côté immeubles/Location).
    final activeChambres = chambres.where((c) => c.isActive).toList();
    final activeImmeubleIds = activeChambres.map((c) => c.immeubleId).toSet();
    final immeubleEquip = <int, Set<String>>{};
    for (final c in activeChambres) {
      final labels = equipMap[c.id];
      if (labels == null || labels.isEmpty) continue;
      immeubleEquip
          .putIfAbsent(c.immeubleId, () => <String>{})
          .addAll(labels);
    }
    final activeImmeubles =
        immeubles.where((i) => activeImmeubleIds.contains(i.id)).toList();

    return ListingsData(
      chambres: chambres,
      immeubles: activeImmeubles,
      chargesMap: chargesMap,
      equipMap: equipMap,
      dispoMap: dispoMap,
      immeubleEquip: immeubleEquip,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ListingsData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 240,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return SizedBox(
            height: 240,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text('Erreur : ${snapshot.error}',
                    style: AppTypography.bodyMd),
              ),
            ),
          );
        }

        final data = snapshot.data!;
        // Une seule et même sélection pour la liste et pour la carte
        // (`selectListings`), triée par nom : les deux catégories se mélangent
        // sans section ni ordre erratique.
        //
        // Sur la carte, la requête textuelle n'est PAS passée en filtre : elle
        // sert à cadrer la vue (voir `ListingsMapView`). Retrancher des points
        // pendant qu'on balaie une zone ferait disparaître, sans explication,
        // des biens pourtant visibles à l'écran.
        final items = selectListings(
          data: data,
          filter: widget.filter,
          searchQuery: widget.showMap ? '' : widget.searchQuery,
          showLocation: widget.showLocation,
          showColocation: widget.showColocation,
        );

        if (widget.showMap) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: ListingsMapView(
              items: items,
              filter: widget.filter,
              searchQuery: widget.searchQuery,
              focusMapKey: widget.mapFocusKey,
              activePoiCategories: widget.activePoiCategories,
              onTapChambre: widget.onTapChambre,
              onTapImmeuble: widget.onTapImmeuble,
            ),
          );
        }

        if (items.isEmpty) {
          return SizedBox(
            height: 240,
            child: Center(
              child: Text(
                widget.searchQuery.isNotEmpty || !widget.filter.isEmpty
                    ? 'Aucune annonce ne correspond aux filtres.'
                    : 'Aucune annonce disponible.',
                style: AppTypography.bodyLg,
              ),
            ),
          );
        }

        return GridView.builder(
          padding: const EdgeInsets.all(AppSpacing.md),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 420,
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            mainAxisExtent: 470,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return switch (item) {
              ChambreListing(chambre: final c) => ChambreCard(
                  chambre: c,
                  equipementLabels: data.equipMap[c.id] ?? const [],
                  charges: data.chargesMap[c.id] ?? const [],
                  disponibilite: data.dispoMap[c.id],
                  showTypeBadge: true,
                  onTap: () => widget.onTapChambre?.call(c.id),
                ),
              ImmeubleListing(immeuble: final imm) => ImmeubleCard(
                  immeuble: imm,
                  showTypeBadge: true,
                  onTap: () => widget.onTapImmeuble?.call(imm.id),
                ),
            };
          },
        );
      },
    );
  }
}
