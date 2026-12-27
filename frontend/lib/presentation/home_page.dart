import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/presentation/app_search_bar.dart';
import 'package:habitafrance/presentation/chambres/chambre_detail_page.dart';
import 'package:habitafrance/presentation/home/home_listings_grid.dart';
import 'package:habitafrance/presentation/home/listings_model.dart' show ListingKeys;
import 'package:habitafrance/presentation/immeubles/immeuble_public_detail_page.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/presentation/messagerie/discussion_page.dart';
import 'package:habitafrance/presentation/nav/app_sidebar.dart';
import 'package:habitafrance/presentation/widgets/filter_panel.dart';
import 'package:habitafrance/presentation/widgets/map_mode_toggle.dart';
import 'package:habitafrance/presentation/widgets/map_poi_filter_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.title = 'Home', this.initialFilter});

  final String? title;

  /// Filtre déjà composé ailleurs — typiquement les deux réponses données dans
  /// la conversation de la page d'accueil publique (ville + budget, voir
  /// `LandingPage`). `null` = on ouvre sur tout le catalogue.
  ///
  /// C'est une valeur de DÉPART : l'écran en reste maître ensuite (le visiteur
  /// peut tout rouvrir depuis le panneau de filtres).
  final ChambreFilter? initialFilter;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  late final SidebarXController _navCtrl;

  List<ChambreModel> _listCache = [];
  bool _isExpanded = false;
  String _searchQuery = '';
  late ChambreFilter _chambreFilter = widget.initialFilter ?? ChambreFilter.empty;
  int? _detailChambreId;
  int? _detailImmeubleId;

  /// Immeuble depuis la fiche duquel la chambre affichée a été ouverte (null =
  /// chambre ouverte depuis la liste ou la carte). « Retour » de la chambre y
  /// ramène, au lieu de sauter directement à la liste.
  int? _chambreOrigineImmeubleId;

  /// Fil de discussion ouvert depuis une annonce (« Discuter avec le
  /// propriétaire ») : rendu DANS le cadre, par-dessus la fiche, menu conservé.
  /// La fiche reste mémorisée — fermer le fil y ramène.
  int? _discussionDemandeId;

  // La home affiche Location et Colocations en même temps (chacun togglable
  // indépendamment). Au moins un des deux doit rester actif (voir
  // [_toggleSection]) ; les filtres et ces deux toggles sont conservés tels
  // quels quand on ouvre une fiche détail puis qu'on revient à l'accueil.
  bool _showLocation = true;
  bool _showColocation = true;

  /// Résultats affichés sur une carte plutôt qu'en grille. C'est un mode
  /// d'affichage, pas un filtre : les filtres et les deux bascules de
  /// catégorie continuent de s'appliquer à l'identique.
  bool _mapMode = false;

  /// Points d'intérêt superposés sur la carte (« Filtres carte » — n'apparaît
  /// que quand [_mapMode] est actif). Conservés même si on repasse en liste,
  /// pour ne pas les faire redécocher au prochain aller-retour.
  Set<MapPoiCategory> _poiCategories = const {};

  /// Requête de focus explicite posée par « Voir sur la carte » (bouton d'une
  /// fiche détail) : la clé (`ListingKeys.chambre/immeuble`) de l'annonce sur
  /// laquelle centrer la carte et ouvrir la fiche, la prochaine fois qu'elle
  /// se monte. `ListingsMapView` la consomme une seule fois (mémorise la
  /// dernière traitée) — inutile de la remettre à null ici.
  String? _mapFocusKey;

  /// Reconstruit le menu (« Se connecter » ↔ « Mon espace ») quand la session
  /// change sans quitter l'accueil — ex. connexion depuis « Entrer en contact ».
  StreamSubscription<dynamic>? _authSub;

  @override
  void initState() {
    super.initState();
    _authSub = AuthService.onAuthStateChange.listen((_) {
      if (mounted) setState(() {});
    });
    _navCtrl = SidebarXController(selectedIndex: 0, extended: true);
    // Seul item du menu = « Accueil » : un clic dessus notifie toujours
    // (même index), qu'on soit déjà sur la liste ou pas — on s'en sert pour
    // fermer une éventuelle fiche détail ouverte SANS toucher aux filtres/
    // toggles, qui restent tels que l'utilisateur les avait laissés.
    _navCtrl.addListener(_onAccueilTapped);
  }

  @override
  void dispose() {
    ContactIntentStore.viewing = null;
    _authSub?.cancel();
    _navCtrl.removeListener(_onAccueilTapped);
    _navCtrl.dispose();
    super.dispose();
  }

  void _onAccueilTapped() {
    if (!mounted) return;
    if (_detailChambreId == null &&
        _detailImmeubleId == null &&
        _discussionDemandeId == null) {
      return;
    }
    setState(() {
      _detailChambreId = null;
      _detailImmeubleId = null;
      _chambreOrigineImmeubleId = null;
      _discussionDemandeId = null;
    });
  }

  void _toggleSection({bool? location, bool? colocation}) {
    final newLocation = location ?? _showLocation;
    final newColocation = colocation ?? _showColocation;
    // Garde : au moins une des deux catégories doit rester visible. Le clic
    // ne doit pas sembler « mort » : on dit pourquoi rien ne change.
    if (!newLocation && !newColocation) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Gardez au moins une catégorie affichée : '
              'Location ou Colocations.'),
          duration: Duration(seconds: 3),
        ));
      return;
    }
    setState(() {
      _showLocation = newLocation;
      _showColocation = newColocation;
    });
  }

  Future<void> _doLogout() async {
    await AuthService.signOut();
    if (mounted) setState(() {});
  }

  Widget _buildSidebar({required bool isNarrow}) {
    final user = AuthService.currentUser;
    final isLoggedIn = AuthService.isLoggedIn;

    return AppSidebar(
      controller: _navCtrl,
      showToggleButton: !isNarrow,
      items: const [
        SidebarXItem(icon: Icons.home_outlined, label: 'Accueil'),
      ],
      footerBuilder: (ctx, extended) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLoggedIn) ...[
            SidebarActionButton(
              extended: extended,
              icon: Icons.manage_accounts_outlined,
              label: 'Mon espace',
              onTap: () {
                if (isNarrow) Navigator.of(ctx).pop();
                Navigator.of(ctx).pushNamed('/profile');
              },
            ),
            SidebarActionButton(
              extended: extended,
              icon: Icons.logout,
              label: 'Se déconnecter',
              onTap: _doLogout,
              color: AppColors.error,
            ),
          ] else
            SidebarActionButton(
              extended: extended,
              icon: Icons.login,
              label: 'Se connecter',
              onTap: () {
                if (isNarrow) Navigator.of(ctx).pop();
                showConnexionDialog(ctx);
              },
              color: AppColors.primary,
            ),
          Padding(
            padding: EdgeInsetsGeometry.symmetric(vertical: 8.0),
            child: Divider(height: 1, thickness: 1, color: AppColors.outline),
          ),
          SizedBox(height: 4),
        ],
      ),
      userEmail: user?.email,
    );
  }

  /// Publie l'annonce affichée pour le pop-up de connexion : si un visiteur y
  /// choisit « S'inscrire », il saura quelle annonce il voulait contacter (B1).
  void _publishViewing() {
    final chambreId = _detailChambreId;
    final immeubleId = _detailImmeubleId;
    if (chambreId != null) {
      String? label;
      for (final c in _listCache) {
        if (c.id == chambreId) label = c.roomName;
      }
      ContactIntentStore.viewing =
          ContactIntent(chambreId: chambreId, label: label);
    } else if (immeubleId != null) {
      ContactIntentStore.viewing = ContactIntent(immeubleId: immeubleId);
    } else {
      ContactIntentStore.viewing = null;
    }
  }

  Widget _buildBody() {
    _publishViewing();
    // Fiche immeuble/chambre rendue dans le cadre principal (menu conservé à
    // gauche). Prioritaire : « Retour » efface l'immeuble et, si on venait
    // d'une chambre (_detailChambreId encore défini), on retombe dessus.
    // Discussion ouverte depuis une annonce : dans le cadre (jamais une
    // nouvelle route). Une déconnexion la referme (plus rien à lire).
    if (_discussionDemandeId != null && AuthService.isLoggedIn) {
      return DiscussionView(
        demandeId: _discussionDemandeId!,
        onClose: () => setState(() => _discussionDemandeId = null),
      );
    }
    if (_detailImmeubleId != null) {
      return ImmeublePublicDetailView(
        immeubleId: _detailImmeubleId!,
        onBack: () => setState(() => _detailImmeubleId = null),
        onOuvrirDiscussion: (id) => setState(() => _discussionDemandeId = id),
        // La chambre s'ouvre dans le cadre (et non sur la route `/chambre`) ;
        // « Retour » de la chambre ramène à CETTE fiche immeuble (mémorisée
        // dans _chambreOrigineImmeubleId), pas à la liste.
        onVoirChambre: (id) => setState(() {
          _chambreOrigineImmeubleId = _detailImmeubleId;
          _detailChambreId = id;
          _detailImmeubleId = null;
        }),
        onVoirSurCarte: () => setState(() {
          _mapMode = true;
          _mapFocusKey = ListingKeys.immeuble(_detailImmeubleId!);
          _detailImmeubleId = null;
        }),
      );
    }
    if (_detailChambreId != null) {
      return ChambreDetailView(
        onVoirSurCarte: () => setState(() {
          _mapMode = true;
          _mapFocusKey = ListingKeys.chambre(_detailChambreId!);
          _detailChambreId = null;
          _chambreOrigineImmeubleId = null;
        }),
        chambreId: _detailChambreId!,
        // Chambre ouverte depuis une fiche immeuble → retour à cet immeuble ;
        // sinon retour à la liste.
        onBack: () => setState(() {
          _detailImmeubleId = _chambreOrigineImmeubleId;
          _chambreOrigineImmeubleId = null;
          _detailChambreId = null;
        }),
        onOuvrirDiscussion: (id) => setState(() => _discussionDemandeId = id),
        onVoirImmeuble: (id) => setState(() => _detailImmeubleId = id),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.md),
        FilterPanel(
          filter: _chambreFilter,
          onChanged: (f) => setState(() => _chambreFilter = f),
          modules: const {
            FilterModule.localisation,
            FilterModule.meuble,
            FilterModule.typeImmeuble,
            FilterModule.surface,
            FilterModule.prix,
            FilterModule.equipements,
            FilterModule.charges,
            FilterModule.disponibilite,
          },
          trailingAtStart: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: AppSpacing.sm),
              // Collée au bouton « Filtres » : chercher sur la carte est une
              // autre façon de parcourir les mêmes résultats, pas une
              // catégorie de bien — d'où sa place avant le séparateur.
              MapModeToggle(
                selected: _mapMode,
                onTap: () => setState(() => _mapMode = !_mapMode),
              ),
              // « Filtres carte » — seulement quand la carte est affichée :
              // superposer supermarchés/transports/vélos n'a pas de sens sur
              // une grille de cartes.
              if (_mapMode) ...[
                const SizedBox(width: AppSpacing.sm),
                MapPoiFilterButton(
                  selected: _poiCategories,
                  onChanged: (c) => setState(() => _poiCategories = c),
                ),
              ],
              const SizedBox(width: AppSpacing.sm),
              const _FilterBarSeparator(),
              const SizedBox(width: AppSpacing.sm),
              _BienTypeToggleButton(
                icon: Icons.apartment_outlined,
                label: 'Voir Location',
                selected: _showLocation,
                onTap: () => _toggleSection(location: !_showLocation),
              ),
              const SizedBox(width: AppSpacing.sm),
              _BienTypeToggleButton(
                icon: Icons.groups_outlined,
                label: 'Voir Colocations',
                selected: _showColocation,
                onTap: () => _toggleSection(colocation: !_showColocation),
              ),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: () {
              if (_isExpanded) {
                setState(() => _isExpanded = false);
                FocusScope.of(context).unfocus();
              }
            },
            child: HomeListingsGrid(
              filter: _chambreFilter,
              searchQuery: _searchQuery,
              showLocation: _showLocation,
              showColocation: _showColocation,
              showMap: _mapMode,
              mapFocusKey: _mapFocusKey,
              activePoiCategories: _poiCategories,
              onChambresLoaded: (data) => _listCache = data,
              onResetFilters: () =>
                  setState(() => _chambreFilter = ChambreFilter.empty),
              onTapChambre: (id) => setState(() {
                _chambreOrigineImmeubleId = null;
                _detailChambreId = id;
              }),
              onTapImmeuble: (id) => setState(() => _detailImmeubleId = id),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 800;
    final sidebar = _buildSidebar(isNarrow: isNarrow);
    final body = _buildBody();

    if (isNarrow) {
      return Scaffold(
        key: _scaffoldKey,
        drawer: sidebar,
        appBar: AppSearchBar(
          listCache: _listCache,
          isExpanded: _isExpanded,
          onTap: () => setState(() => _isExpanded = true),
          onSearch: (value) => setState(() => _searchQuery = value),
          leading: IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Ouvrir le menu',
            onPressed: () {
              if (!_navCtrl.extended) _navCtrl.setExtended(true);
              _scaffoldKey.currentState?.openDrawer();
            },
          ),
        ),
        body: body,
      );
    }

    // Desktop : la sidebar occupe toute la hauteur à gauche ; la barre du haut
    // (recherche + « Mon compte ») reste à droite, sous le haut de la sidebar.
    final topBar = AppSearchBar(
      listCache: _listCache,
      isExpanded: _isExpanded,
      onTap: () => setState(() => _isExpanded = true),
      onSearch: (value) => setState(() => _searchQuery = value),
    );

    return Scaffold(
      body: Row(
        children: [
          sidebar,
          Expanded(
            child: Column(
              children: [
                SizedBox(height: topBar.preferredSize.height, child: topBar),
                Expanded(child: body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Petit séparateur vertical entre le bouton « Filtres » et les puces
/// Location/Colocations — signale que ces deux groupes de contrôles sont
/// distincts (Filtres = affine la liste ; Location/Colocations = catégories
/// affichées).
class _FilterBarSeparator extends StatelessWidget {
  const _FilterBarSeparator();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: AppColors.outlineVariant,
    );
  }
}

/// Bouton toggle « Voir Location » / « Voir Colocations » — même gabarit que
/// [FilterButton] (dimensions, pilule, élévation) pour rester bien visible et
/// tactile en responsive ; coché (icône ✓) quand actif. Indépendants l'un de
/// l'autre (pas un choix exclusif) — au moins un reste actif, voir
/// [_HomePageState._toggleSection].
class _BienTypeToggleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _BienTypeToggleButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primary : AppColors.onSurfaceVariant;
    // Interrupteur lu comme tel par les lecteurs d'écran (« activé/désactivé »)
    // et cible ≥ 44 px : la pilule ne dépend plus du seul padding.
    return Semantics(
      button: true,
      toggled: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: _pill(fg),
    );
  }

  Widget _pill(Color fg) {
    return Material(
      color:
          selected ? AppColors.primaryFixed : AppColors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.borderFull,
        side: BorderSide(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.55)
              : AppColors.outlineVariant,
        ),
      ),
      elevation: AppTheme.raisedButtonElevation,
      shadowColor: AppTheme.raisedButtonShadowColor,
      child: InkWell(
        borderRadius: AppRadius.borderFull,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 10,
            ),
            child: Center(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    label,
                    style: AppTypography.labelMd
                        .copyWith(fontWeight: FontWeight.w600, color: fg),
                  ),
                  if (selected) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(Icons.check, size: 18, color: fg),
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
