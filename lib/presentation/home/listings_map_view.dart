import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:habitafrance/data/datasources/address_search.dart';
import 'package:habitafrance/data/datasources/map_poi_service.dart';
import 'package:habitafrance/data/datasources/route_service.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/data/models/map_route.dart';
import 'package:habitafrance/presentation/home/listings_map_card.dart';
import 'package:habitafrance/presentation/home/listings_map_hero_card.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/presentation/widgets/itinerary_origin_dialog.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:habitafrance/theme/app_theme_legacy.dart';

/// Recherche des annonces **sur une carte**.
///
/// ## Le fond de carte : Géoplateforme (IGN)
///
/// Les tuiles viennent de `data.geopf.fr` — le service public français, celui
/// de cartes.gouv.fr. Deux raisons de le préférer à un fournisseur commercial :
/// il est **gratuit et sans clé d'API** (donc rien à provisionner, rien à faire
/// fuiter dans un build web, aucun quota qui saute un dimanche), et le projet
/// s'y adresse déjà pour le géocodage des adresses (BAN, même domaine).
///
/// **Trois styles** ([_MapBaseLayer]), sélecteur en haut à droite : Plan
/// (défaut), Satellite (`ORTHOIMAGERY.ORTHOPHOTOS`, photos aériennes), Relief
/// (le Plan + un estompage semi-transparent des reliefs,
/// `IGNF_ELEVATION.ELEVATIONGRIDCOVERAGE.SHADOW`). Les trois sont publiques,
/// sans clé, vérifiées par un `curl` avant intégration.
///
/// L'attribution « © IGN — Géoplateforme » est **obligatoire** (licence
/// ouverte) : elle est rendue par [RichAttributionWidget] et ne doit pas être
/// retirée.
///
/// ## Popups d'annonce, au-dessus du marqueur
///
/// Cliquer un point ouvre sa fiche (photos, prix, « Voir détails ») **juste
/// au-dessus de lui**, via `flutter_map_marker_popup` (dépendance de
/// `flutter_map_marker_cluster`, donc déjà dans l'app — pas de paquet en
/// plus). Ce n'est pas la position de la fiche qui est câblée à la main :
/// c'est le rôle même de ce paquet, qui la recalcule à chaque geste. D'où le
/// [PopupScope] qui enveloppe la carte — **sans lui, taper un marqueur lève
/// une exception** (le paquet cherche un `PopupState` fourni par un ancêtre ;
/// `flutter_map_marker_cluster` ne le fournit pas lui-même, il suppose que
/// l'appelant le fait).
///
/// ## Ce que la recherche fait ici, et pourquoi ce n'est pas un filtre
///
/// Dans la liste, taper « Normandie » **retranche** les annonces qui ne
/// correspondent pas. Sur la carte, ce serait un contresens : on regarde une
/// zone, et les biens de la commune voisine — visibles à l'écran — auraient
/// disparu sans raison lisible. Ici la requête sert donc à **cadrer** :
///
/// 1. on cherche les annonces dont le texte correspond et on ajuste la vue
///    dessus ([_fitTo]) ; c'est ce qui fait marcher « Normandie », « Calvados »
///    ou « Caen » sans dépendre d'un service tiers, puisque région, département
///    et ville sont déjà portés par chaque bien ;
/// 2. si rien ne correspond, on **géocode** la requête via la BAN et on s'y
///    rend quand même — voir un quartier vide, c'est une réponse ; ne rien voir
///    bouger, non. La BAN ne connaît pas les régions (« Normandie » lui rend
///    une rue en Bretagne), d'où l'ordre : nos données d'abord, elle ensuite.
///
/// Les **filtres** (panneau « Filtres »), eux, s'appliquent bel et bien : ils
/// arrivent déjà appliqués dans [items], produits par `selectListings`, la même
/// fonction que la liste. C'est ce qui garantit que les deux vues montrent le
/// même ensemble.
///
/// ## « Voir sur la carte »
///
/// Un bouton posé dans la fiche détail d'un bien (`onVoirSurCarte`, côté
/// appelant) demande de retrouver ce bien-ci sur la carte. Il transite par
/// [focusMapKey] (voir `ListingKeys`) : dès que la carte est prête et que ce
/// bien est dans [items], elle s'y centre et ouvre sa fiche — sans qu'aucun
/// écran n'ait besoin de connaître la façon dont la carte s'y prend.
///
/// ## Un marqueur par IMMEUBLE, pas par annonce
///
/// Une colocation pose plusieurs [ChambreListing] au **même point** (celui de
/// l'immeuble qui les contient). Un marqueur par chambre aurait empilé des
/// pins strictement superposés, indissociables même sans clustering. [items]
/// est donc regroupé par [ListingItem.immeubleId] ([_MapGroup]) : un immeuble
/// = un marqueur, quel que soit son nombre de chambres.
///
/// Cliquer ce marqueur fait deux choses à la fois : la carte se **centre et
/// zoome sur l'emplacement exact** du bâtiment (`onMarkerTap` →
/// [_detailZoom]), et sa fiche s'ouvre au-dessus. Un immeuble à une seule
/// annonce montre un [ListingMapCard] classique ; à plusieurs chambres, un
/// [ListingMapHeroCard] — même présentation, mais en carrousel (glisser pour
/// voir les autres chambres du bâtiment), avec un **unique** bouton fermer
/// pour tout le groupe.
///
/// ## Points d'intérêt (« Filtres carte »)
///
/// [activePoiCategories] (piloté par `MapPoiFilterButton`, côté appelant)
/// superpose des points OpenStreetMap (via [MapPoiService]) — supermarchés,
/// transports en commun, stations de vélos… Ce sont des données **externes**,
/// jamais mélangées aux annonces : icônes/couleurs distinctes, jamais dans
/// le cluster des biens, aucun impact sur [items]. Ils ne sont interrogés
/// qu'à partir de [_poiMinZoom] (une requête à l'échelle de la France entière
/// n'a pas de sens et surchargerait le service public) et re-demandés (avec
/// un court anti-rebond) à chaque déplacement de la carte, sur sa zone
/// visible du moment.
class ListingsMapView extends StatefulWidget {
  /// Les annonces à placer — **déjà filtrées** par le panneau de filtres.
  final List<ListingItem> items;

  /// La requête tapée dans la barre du haut. Sert au cadrage, pas au tri.
  final String searchQuery;

  /// Filtres actifs — sert uniquement à choisir le bon message quand la carte
  /// est vide (« aucun résultat » ≠ « aucune annonce »).
  final ChambreFilter filter;

  /// Clé (`ListingKeys.chambre/immeuble`) de l'annonce à centrer et dont la
  /// fiche doit s'ouvrir — posée par « Voir sur la carte ». Traitée une seule
  /// fois par valeur (voir la doc de la classe).
  final String? focusMapKey;

  /// Catégories de points d'intérêt à superposer (« Filtres carte »).
  final Set<MapPoiCategory> activePoiCategories;

  final void Function(int chambreId)? onTapChambre;
  final void Function(int immeubleId)? onTapImmeuble;

  const ListingsMapView({
    super.key,
    required this.items,
    required this.filter,
    this.searchQuery = '',
    this.focusMapKey,
    this.activePoiCategories = const {},
    this.onTapChambre,
    this.onTapImmeuble,
  });

  @override
  State<ListingsMapView> createState() => _ListingsMapViewState();
}

/// Hauteur de l'épingle d'un bien — la fiche se pose juste au-dessus.
const double mapPinHeight = 46;

/// Marge gardée sous l'épingle quand la carte est trop basse pour centrer le
/// bloc « fiche + épingle » (laisse l'attribution IGN lisible).
const double _popupBottomMargin = 28;

/// De combien de pixels placer le bien SOUS le centre de la carte pour que sa
/// fiche (hauteur [popupHeight], posée au-dessus d'une épingle de
/// [mapPinHeight]) tienne dans une carte haute de [mapHeight].
///
/// Fonction pure, publique pour être testée sans monter de carte.
double mapPopupCenterShift({
  required double? mapHeight,
  required double popupHeight,
}) {
  if (mapHeight == null || !mapHeight.isFinite || mapHeight <= 0) return 0;
  // Idéal : le bloc « fiche + épingle » centré → le bien à mi-hauteur du bloc
  // sous le centre.
  final ideal = (popupHeight + mapPinHeight) / 2;
  // Plafond : l'épingle ne sort pas par le bas.
  final max = mapHeight / 2 - _popupBottomMargin;
  return ideal.clamp(0.0, max < 0 ? 0.0 : max);
}

class _ListingsMapViewState extends State<ListingsMapView> {
  final _map = MapController();
  final _popupController = PopupController();

  /// Vue par défaut : la France entière. Un utilisateur qui ouvre la carte sans
  /// rien chercher doit voir de quoi se repérer, pas un carré d'océan.
  static const _franceCenter = LatLng(46.6, 2.4);
  static const _franceZoom = 5.4;

  static const _minZoom = 3.0;
  static const _maxZoom = 18.0;

  /// Zoom appliqué en cliquant un marqueur ou via « Voir sur la carte » —
  /// échelle du bâtiment/de la rue, pour vraiment « montrer où est l'immeuble »
  /// plutôt que le laisser un point parmi d'autres à l'échelle de la ville.
  static const _detailZoom = 16.0;

  _MapBaseLayer _layer = _MapBaseLayer.plan;

  /// Vrai pendant un géocodage BAN (recherche d'une zone sans annonce).
  bool _geocoding = false;

  /// En-deçà de ce zoom, une requête de points d'intérêt engloberait une
  /// région entière — ni utile à l'écran, ni raisonnable pour le service
  /// public interrogé (Overpass). Le sélecteur avertit plutôt que d'appeler.
  static const _poiMinZoom = 13.0;

  List<MapPoiItem> _pois = const [];
  bool _loadingPois = false;
  Timer? _poiDebounce;
  int _poiRequestId = 0;

  /// Dernière requête de cadrage / de focus traitée — évite de rejouer le
  /// même mouvement à chaque frame.
  String? _lastHandledQuery;
  String? _lastFocusKey;

  /// La carte est-elle prête ? `MapController.move` avant le premier rendu
  /// lève une exception ; on attend l'événement d'initialisation.
  bool _ready = false;

  /// Le message d'aide, fermé manuellement (X) — ne revient pas tant que ce
  /// widget vit, même si la recherche redevient vide entre-temps.
  bool _hintDismissed = false;

  /// L'itinéraire affiché (bouton « Itinéraire » d'une fiche), s'il y en a
  /// un. Indépendant des popups d'annonce : fermer une fiche ou taper à côté
  /// ne doit jamais faire disparaître un trajet qu'on est en train de
  /// consulter.
  RouteResult? _activeRoute;

  /// Libellé du point de départ (« votre position » ou l'adresse saisie) —
  /// affiché dans le bandeau de résultat, à côté de la distance/durée.
  String? _routeOriginLabel;

  bool _computingRoute = false;

  /// Vue d'avant le calcul d'un itinéraire — restituée à la fermeture du
  /// bandeau (même logique que `_cameraBeforePopup`, mais un trajet et une
  /// fiche n'ont pas la même durée de vie : les mélanger ferait perdre
  /// l'itinéraire au premier tap dans le vide, ou l'inverse).
  ({LatLng center, double zoom})? _cameraBeforeRoute;

  /// Position de la carte **avant** l'ouverture d'une fiche. Cliquer une
  /// épingle zoome sur le quartier du bien (voir `onMarkerTap`) ; refermer la
  /// fiche doit rendre la vue qu'on avait — sinon l'utilisateur se retrouve
  /// perdu au ras du sol après avoir simplement jeté un œil à une annonce, et
  /// doit dézoomer à la main pour reprendre sa recherche.
  ///
  /// Mémorisée à la **première** ouverture seulement : enchaîner les fiches
  /// (A puis B puis C) doit ramener à la vue d'ensemble de départ, pas à
  /// l'épingle précédente.
  ({LatLng center, double zoom})? _cameraBeforePopup;

  /// Fournisseur de tuiles du fond de carte, **créé une seule fois** : le
  /// `TileLayer` ferme le client HTTP du fournisseur qu'on lui passe quand il
  /// quitte l'arbre, donc en fabriquer un à chaque `build` fuiterait des
  /// clients (et en fermerait un encore en cours d'usage).
  ///
  /// ⚠️ **`abortObsoleteRequests: false`** — la vraie cause du flot d'erreurs
  /// `ClientException` en console à chaque **double-clic de zoom**. Quand une
  /// tuile devient obsolète pendant l'animation, `flutter_map` complète son
  /// `cancelLoading`, ce qui déclenche `AbortController.abort()` dans
  /// `BrowserClient.send` (`browser_client.dart:80` — la ligne en tête de la
  /// trace). Le corps de la réponse en cours de lecture part alors en erreur
  /// `AbortError`, et selon la course entre l'annulation et le drainage du
  /// flux par le `RetryClient`, `package:http` la relance depuis un
  /// `onCancel` que **personne n'attend** → erreur asynchrone non
  /// interceptée, remontée par Flutter. Elle naît **dans le client HTTP**,
  /// hors de la chaîne `await` de `flutter_map` : ni `silenceExceptions` ni un
  /// `try/catch` de notre côté ne peuvent l'attraper. Renoncer à l'annulation
  /// (comportement d'avant flutter_map 8) coûte quelques tuiles téléchargées
  /// pour rien ; c'est le prix d'une console propre.
  ///
  /// `silenceExceptions` reste vrai pour le reste : une tuile en 404, un
  /// serveur IGN qui bronche, c'est cosmétique — tuile transparente plutôt
  /// qu'exception.
  final NetworkTileProvider _baseTiles = NetworkTileProvider(
    silenceExceptions: true,
    abortObsoleteRequests: false,
  );

  /// Idem pour la surimpression « Relief », qui elle **entre et sort** de
  /// l'arbre au gré du sélecteur de fond : son `TileLayer` disposera ce
  /// fournisseur en partant, il faut donc en refaire un à chaque retour du
  /// calque (voir `_setLayer`).
  NetworkTileProvider? _reliefTiles;

  /// Les marqueurs du dernier `build`, par clé de **groupe** (un marqueur par
  /// immeuble — voir la doc de la classe) — **c'est la même instance** qui
  /// doit être passée à `PopupController.showPopupsOnlyFor` : `Marker` n'a
  /// pas de `==` de valeur, donc en fabriquer un nouveau ailleurs ne
  /// matcherait jamais celui que le calque a réellement rendu, et le popup ne
  /// s'ouvrirait jamais.
  Map<String, Marker> _markersByKey = {};
  Map<String, _MapGroup> _groupsByKey = {};

  /// Un `PageController` par groupe à plusieurs chambres — persistant tant
  /// que le groupe existe : un contrôleur reconstruit à chaque `build` (ex.
  /// dans le `popupBuilder`) ramènerait le carrousel à sa première page à
  /// chaque rebuild du parent (bascule de fond de carte, `setState`
  /// quelconque), même en pleine consultation.
  final Map<String, PageController> _heroControllers = {};

  List<ListingItem> get _placeables =>
      widget.items.where((i) => i.position != null).toList();

  /// Changement de fond de carte. Le calque « Relief » n'existe dans l'arbre
  /// que pour ce style : en partant il ferme le client HTTP de son fournisseur
  /// de tuiles, il lui en faut donc un neuf à chaque retour (un client fermé
  /// ne sert plus rien).
  void _setLayer(_MapBaseLayer l) {
    setState(() {
      _layer = l;
      if (l == _MapBaseLayer.relief) {
        _reliefTiles = NetworkTileProvider(
          silenceExceptions: true,
          abortObsoleteRequests: false,
        );
      } else {
        _reliefTiles = null;
      }
    });
  }

  @override
  void dispose() {
    _poiDebounce?.cancel();
    for (final c in _heroControllers.values) {
      c.dispose();
    }
    _popupController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ListingsMapView old) {
    super.didUpdateWidget(old);
    // Le focus explicite (« Voir sur la carte ») prime sur le cadrage par
    // texte : c'est un geste plus précis, il doit toujours gagner.
    if (widget.focusMapKey != null && widget.focusMapKey != _lastFocusKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleFocus());
      return;
    }
    if (widget.searchQuery != old.searchQuery) {
      _scheduleFrame();
    } else if (!_memesAnnonces(old.items, widget.items) ||
        (!identical(widget.filter, old.filter) && !widget.filter.isEmpty)) {
      // Même requête, mais la sélection a changé : un filtre a été posé ou
      // retiré (ou une bascule Location/Colocation).
      //
      // Second cas — le filtre a changé SANS changer la sélection (« Caen »
      // alors que tous les biens sont déjà à Caen) : avant, rien ne bougeait
      // et la carte restait sur la France entière, comme si le filtre n'avait
      // rien fait. Poser un filtre est un geste de recherche : la vue se cale
      // sur ce qu'il retient. (`identical` : `ChambreFilter` n'a pas de `==`
      // de valeur, et le panneau émet une nouvelle instance à chaque geste.)
      _scheduleReframeAfterFilter();
    }
    if (widget.activePoiCategories != old.activePoiCategories) {
      if (widget.activePoiCategories.isEmpty) {
        _poiDebounce?.cancel();
        setState(() {
          _pois = const [];
          _loadingPois = false;
        });
      } else {
        _schedulePoiFetch();
      }
    }
  }

  void _onMapReady() {
    _ready = true;
    if (widget.focusMapKey != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleFocus());
    } else {
      _scheduleFrame();
    }
    if (widget.activePoiCategories.isNotEmpty) _schedulePoiFetch();
  }

  /// Zoome sur un bien **en laissant la place à sa fiche**.
  ///
  /// La fiche s'ouvre AU-DESSUS de l'épingle (`PopupSnap.markerTop`) et mesure
  /// 320 à 350 px : centrer la carte pile sur le bien poussait donc le haut de
  /// la fiche hors du cadre dès que la carte faisait moins de ~800 px de haut
  /// (cas courant côté locataire, où la carte est plus basse) — photo et
  /// pastille de disponibilité rognées. On vise donc un centre situé PLUS HAUT
  /// que le bien, pour que l'ensemble « fiche + épingle » soit centré
  /// verticalement ; si la carte est trop basse pour tout loger, l'épingle
  /// descend jusqu'à la marge du bas (c'est la fiche, pas l'épingle, qu'on
  /// vient lire).
  void _moveToBienAvecFiche(LatLng point, {required int nbAnnonces}) {
    final dy = mapPopupCenterShift(
      mapHeight: _mapHeight,
      popupHeight: nbAnnonces > 1
          ? ListingMapHeroCard.estimatedHeight
          : ListingMapCard.estimatedHeight,
    );
    if (dy <= 0) {
      _map.move(point, _detailZoom);
      return;
    }
    // Décalage en PIXELS converti en coordonnées au zoom d'arrivée (pas au
    // zoom courant : la caméra n'y est pas encore). L'axe y des pixels croît
    // vers le sud, donc « centre plus haut que le bien » = y plus petit.
    final crs = _map.camera.crs;
    final px = crs.latLngToOffset(point, _detailZoom);
    _map.move(crs.offsetToLatLng(px - Offset(0, dy), _detailZoom), _detailZoom);
  }

  /// Hauteur réelle de la carte (relevée par le `LayoutBuilder` de `build`).
  double? _mapHeight;

  /// Mémorise la vue courante avant de plonger sur un bien — une seule fois
  /// par « session de consultation » (voir `_cameraBeforePopup`).
  void _rememberCamera() {
    if (!_ready || _cameraBeforePopup != null) return;
    final cam = _map.camera;
    _cameraBeforePopup = (center: cam.center, zoom: cam.zoom);
  }

  /// Ferme la fiche ouverte **et** rend la vue d'avant le zoom sur le bien.
  void _closePopup() {
    _popupController.hideAllPopups();
    final cam = _cameraBeforePopup;
    _cameraBeforePopup = null;
    if (cam == null || !_ready) return;
    _map.move(cam.center, cam.zoom);
  }

  /// Bouton « Itinéraire » d'une fiche : demande le point de départ (position
  /// actuelle ou adresse — voir `showItineraryOriginDialog`), calcule le
  /// trajet et l'affiche. Reste silencieux si l'utilisateur annule le
  /// dialogue ou n'a pas de coordonnées connues pour ce bien.
  Future<void> _startItineraire(ListingItem item) async {
    final destination = item.position;
    if (destination == null) return;
    _popupController.hideAllPopups();

    final origin = await showItineraryOriginDialog(context);
    if (origin == null || !mounted) return;

    setState(() => _computingRoute = true);
    final route = await RouteService.fetch(
      origin: origin.point,
      destination: LatLng(destination.lat, destination.lon),
      profile: _activeRoute?.profile ?? RouteProfile.voiture,
    );
    if (!mounted) return;

    if (route == null) {
      setState(() => _computingRoute = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Impossible de calculer l'itinéraire pour le moment.",
          ),
        ),
      );
      return;
    }

    // Une seule fois : un deuxième itinéraire consulté juste après le premier
    // ne doit pas écraser le point de vue d'avant le tout premier calcul.
    _cameraBeforeRoute ??= _ready
        ? (center: _map.camera.center, zoom: _map.camera.zoom)
        : null;
    setState(() {
      _activeRoute = route;
      _routeOriginLabel = origin.label;
      _computingRoute = false;
    });
    _fitRoute(route);
  }

  /// Recalcule le trajet affiché avec un autre profil (voiture/à pied), sans
  /// rouvrir le dialogue de point de départ — le bandeau de résultat porte un
  /// bouton à cet effet.
  Future<void> _changeRouteProfile(RouteProfile profile) async {
    final current = _activeRoute;
    if (current == null || current.profile == profile || !mounted) return;
    setState(() => _computingRoute = true);
    final route = await RouteService.fetch(
      origin: current.origin,
      destination: current.destination,
      profile: profile,
    );
    if (!mounted) return;
    if (route == null) {
      setState(() => _computingRoute = false);
      return;
    }
    setState(() {
      _activeRoute = route;
      _computingRoute = false;
    });
    _fitRoute(route);
  }

  void _fitRoute(RouteResult route) {
    if (!_ready) return;
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(route.points),
        padding: const EdgeInsets.all(56),
      ),
    );
  }

  /// Referme le bandeau d'itinéraire et rend la vue d'avant son calcul.
  void _closeItinerary() {
    final cam = _cameraBeforeRoute;
    _cameraBeforeRoute = null;
    setState(() {
      _activeRoute = null;
      _routeOriginLabel = null;
    });
    if (cam != null && _ready) _map.move(cam.center, cam.zoom);
  }

  /// Anti-rebond : un glissé de carte déclenche `onPositionChanged` à chaque
  /// pixel, interroger Overpass à cette fréquence le ferait bannir l'IP pour
  /// abus. On attend une petite pause dans le geste.
  void _schedulePoiFetch() {
    _poiDebounce?.cancel();
    _poiDebounce = Timer(const Duration(milliseconds: 500), _fetchPois);
  }

  Future<void> _fetchPois() async {
    if (!mounted || !_ready) return;
    final categories = widget.activePoiCategories;
    if (categories.isEmpty) return;
    // Blindage total (pas seulement autour de l'appel réseau) : ce `Timer`
    // n'est attendu par personne, donc toute exception échappée deviendrait
    // une erreur non interceptée remontée par Flutter — vu en pratique lors
    // d'un double-tap-zoom rapide, où `onPositionChanged` relance cette
    // fonction à chaque frame de l'animation intégrée de `flutter_map`. Les
    // points d'intérêt sont du superflu ; une requête ratée ne doit jamais
    // se voir ailleurs que par une carte qui n'affiche rien de plus.
    try {
      if (_map.camera.zoom < _poiMinZoom) {
        if (mounted) {
          setState(() {
            _pois = const [];
            _loadingPois = false;
          });
        }
        return;
      }
      final requestId = ++_poiRequestId;
      if (mounted) setState(() => _loadingPois = true);
      final result = await MapPoiService.fetch(
        bounds: _map.camera.visibleBounds,
        categories: categories,
      );
      // Une requête plus récente (nouveau déplacement / nouvelles catégories)
      // a pu partir entre-temps : on ignore une réponse devenue obsolète
      // plutôt que de faire clignoter la carte avec un résultat périmé.
      if (!mounted || requestId != _poiRequestId) return;
      setState(() {
        _pois = result;
        _loadingPois = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPois = false);
    }
  }

  /// Recadre après la frame courante (on ne bouge pas la carte pendant un
  /// build) et seulement si la requête a réellement changé.
  void _scheduleFrame() {
    final q = widget.searchQuery.trim();
    if (q == _lastHandledQuery) return;
    _lastHandledQuery = q;
    // Une nouvelle recherche recadre la carte : revenir à la vue d'avant une
    // fiche ouverte il y a trois recherches n'aurait plus aucun sens.
    _cameraBeforePopup = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyQuery(q));
  }

  /// Deux sélections montrent-elles les mêmes annonces ? Comparaison par
  /// **clés** (pas par longueur : remplacer un filtre par un autre peut
  /// rendre autant de biens, mais pas les mêmes).
  static bool _memesAnnonces(List<ListingItem> a, List<ListingItem> b) {
    if (a.length != b.length) return false;
    final cles = {for (final i in a) i.mapKey};
    return b.every((i) => cles.contains(i.mapKey));
  }

  /// Recadre après un changement de **filtre**.
  ///
  /// Avant, rien ne bougeait : un filtre qui vidait la carte laissait la vue
  /// où elle était, et le retirer ne ramenait pas sur les biens revenus —
  /// l'utilisateur restait devant un fond de carte vide alors que le compteur
  /// annonçait de nouveau des annonces.
  ///
  /// - des biens à montrer → la vue se cale dessus (ceux qui correspondent à
  ///   la requête s'il y en a une, sinon tous) ;
  /// - plus aucun bien → on **ne bouge pas** (le message « Aucune annonce à
  ///   afficher ici » suffit ; sauter ailleurs désorienterait).
  ///
  /// L'ouverture de la carte, elle, reste la vue France entière (choix
  /// documenté, voir [_applyQuery]) : seul un geste de filtrage recadre.
  void _scheduleReframeAfterFilter() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ready) return;
      final placeables = _placeables;
      if (placeables.isEmpty) return;
      final q = widget.searchQuery.trim();
      var cibles = placeables;
      if (q.isNotEmpty) {
        final correspondants = placeables.where((i) {
          return switch (i) {
            ChambreListing(chambre: final c) => matchesText(
              q,
              chambreSearchFields(c),
            ),
            ImmeubleListing(immeuble: final imm) => matchesText(
              q,
              immeubleSearchFields(imm),
            ),
          };
        }).toList();
        // Requête qui ne désigne aucun de nos biens (lieu géocodé) : la vue
        // est déjà sur ce lieu, on la laisse.
        if (correspondants.isEmpty) return;
        cibles = correspondants;
      }
      // La carte vient d'être recadrée : la vue mémorisée avant une fiche
      // n'a plus de sens, et une fiche restée ouverte pointerait peut-être
      // un bien que le filtre vient de retirer.
      _cameraBeforePopup = null;
      _popupController.hideAllPopups();
      _fitTo(cibles);
    });
  }

  /// Centre la carte sur l'annonce visée par [focusMapKey] et ouvre sa fiche.
  /// Idempotent par clé : une même valeur ne rejoue pas le mouvement (sinon un
  /// simple changement de filtre, qui reconstruit la liste, ramènerait sans
  /// cesse la vue dessus).
  void _handleFocus() {
    if (!mounted || !_ready) return;
    final key = widget.focusMapKey;
    if (key == null || key == _lastFocusKey) return;
    _lastFocusKey = key;

    ListingItem? target;
    _MapGroup? group;
    for (final g in _groupsByKey.values) {
      for (final item in g.items) {
        if (item.mapKey == key) {
          target = item;
          group = g;
          break;
        }
      }
      if (group != null) break;
    }
    // Pas trouvé (bien sans coordonnées, ou pas dans cette sélection filtrée)
    // → on ne bouge pas la carte plutôt que de sauter dans le vide.
    if (target == null || group == null) return;

    _rememberCamera();
    _moveToBienAvecFiche(
      LatLng(target.position!.lat, target.position!.lon),
      nbAnnonces: group.items.length,
    );

    // Immeuble à plusieurs chambres : le carrousel doit s'ouvrir sur CELLE
    // qu'on visait, pas systématiquement sur la première.
    if (group.items.length > 1) {
      final idx = group.items.indexWhere((i) => i.mapKey == key);
      _heroControllers[group.mapKey]?.dispose();
      _heroControllers[group.mapKey] = PageController(
        initialPage: idx < 0 ? 0 : idx,
      );
    }

    final marker = _markersByKey[group.mapKey];
    if (marker != null) _popupController.showPopupsOnlyFor([marker]);
  }

  Future<void> _applyQuery(String query) async {
    if (!mounted || !_ready) return;

    if (query.isEmpty) {
      // Vue d'ouverture : la France entière — pas un cadrage sur les
      // annonces filtrées. L'utilisateur doit d'abord se repérer sur le pays
      // (et voir le message d'aide, voir `build`) avant de chercher ; il
      // n'atterrit pas zoomé sur le coin où sont ses annonces du moment.
      //
      // Exception : un filtre est DÉJÀ actif quand la carte se monte (bascule
      // liste → carte après avoir filtré, ou carte remontée parce qu'un
      // filtre l'avait vidée). La question « où sont mes résultats ? » est
      // alors déjà posée : on cadre sur les biens filtrés, pas sur le pays.
      final placeables = _placeables;
      if (!widget.filter.isEmpty && placeables.isNotEmpty) {
        _fitTo(placeables);
        return;
      }
      _map.move(_franceCenter, _franceZoom);
      return;
    }

    // 1) Nos propres données : nom, adresse, ville, code postal, département,
    //    région. C'est ce qui répond correctement à une région entière.
    final correspondants = _placeables.where((i) {
      return switch (i) {
        ChambreListing(chambre: final c) => matchesText(
          query,
          chambreSearchFields(c),
        ),
        ImmeubleListing(immeuble: final imm) => matchesText(
          query,
          immeubleSearchFields(imm),
        ),
      };
    }).toList();

    if (correspondants.isNotEmpty) {
      _fitTo(correspondants);
      return;
    }

    // 2) Rien chez nous → on demande à la BAN où c'est, et on y va.
    setState(() => _geocoding = true);
    try {
      final res = await AddressSearchService.search(query);
      if (!mounted) return;
      final point = res.where((s) => s.hasCoordinates).firstOrNull;
      if (point != null && _ready) {
        _map.move(LatLng(point.latitude!, point.longitude!), 12);
      }
    } finally {
      if (mounted) setState(() => _geocoding = false);
    }
  }

  /// Cadre la vue sur un ensemble de points.
  void _fitTo(List<ListingItem> items) {
    if (!_ready || items.isEmpty) return;
    final points = [
      for (final i in items)
        if (i.position case final p?) LatLng(p.lat, p.lon),
    ];
    if (points.isEmpty) return;
    if (points.length == 1) {
      // Un seul point : `fitCamera` sur une boîte de surface nulle donnerait un
      // zoom infini. On se place dessus à une échelle de quartier.
      _map.move(points.first, 15);
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        // Marge : sans elle, les points extrêmes collent au bord et les
        // marqueurs (dessinés vers le haut) sortent du cadre.
        padding: const EdgeInsets.all(56),
        maxZoom: 15,
      ),
    );
  }

  void _zoomBy(double delta) {
    if (!_ready) return;
    final z = (_map.camera.zoom + delta).clamp(_minZoom, _maxZoom);
    _map.move(_map.camera.center, z);
  }

  /// Regroupe les annonces plaçables par immeuble — voir la doc de la classe.
  List<_MapGroup> _groupsOf(List<ListingItem> items) {
    final byImmeuble = <int, List<ListingItem>>{};
    for (final item in items) {
      byImmeuble.putIfAbsent(item.immeubleId, () => []).add(item);
    }
    return [
      for (final entry in byImmeuble.entries)
        _MapGroup(immeubleId: entry.key, items: entry.value),
    ];
  }

  /// `PageController` persistant du carrousel d'un groupe (voir la doc du
  /// champ `_heroControllers`).
  PageController _heroControllerFor(_MapGroup group) {
    return _heroControllers.putIfAbsent(group.mapKey, PageController.new);
  }

  void _openItem(ListingItem item) {
    // On quitte la carte pour la fiche détaillée : pas de retour en arrière
    // de caméra ici (il n'aurait rien à montrer), mais on oublie le repère
    // pour ne pas l'appliquer plus tard, hors contexte.
    _cameraBeforePopup = null;
    _popupController.hideAllPopups();
    switch (item) {
      case ChambreListing(chambre: final c):
        widget.onTapChambre?.call(c.id);
      case ImmeubleListing(immeuble: final i):
        widget.onTapImmeuble?.call(i.id);
    }
  }

  Marker _markerFor(_MapGroup group) {
    final p = group.position;
    return Marker(
      key: ValueKey(group.mapKey),
      point: LatLng(p.lat, p.lon),
      width: 40,
      height: mapPinHeight,
      // La pointe de l'épingle touche le point : l'ancre est en bas.
      alignment: Alignment.topCenter,
      // Widget purement visuel : **aucun geste ici**. La détection de tap qui
      // ouvre le popup appartient à `MarkerClusterLayer` lui-même — un
      // `GestureDetector` posé sur le contenu du marqueur l'intercepterait et
      // le popup ne s'ouvrirait plus jamais (piège documenté du paquet).
      child: _PinIcon(
        colocation: group.isColocation,
        count: group.items.length > 1 ? group.items.length : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final placeables = _placeables;
    final sansPosition = widget.items.length - placeables.length;
    final groups = _groupsOf(placeables);
    _groupsByKey = {for (final g in groups) g.mapKey: g};
    _markersByKey = {for (final g in groups) g.mapKey: _markerFor(g)};
    final markers = _markersByKey.values.toList();

    // Un filtre qui fait disparaître un immeuble entier laisse son
    // `PageController` orphelin — sans ce nettoyage, il fuirait pour de bon
    // (jamais disposé, la clé ne réapparaît pas forcément).
    _heroControllers.removeWhere((key, controller) {
      if (_groupsByKey.containsKey(key)) return false;
      controller.dispose();
      return true;
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        // Hauteur RÉELLE de la carte (pas celle de la fenêtre) : sert à
        // décaler le centre pour que la fiche d'un bien tienne dans le cadre.
        _mapHeight = constraints.hasBoundedHeight ? constraints.maxHeight : null;
        final screenW = MediaQuery.sizeOf(context).width;
        // Sous 600 px (téléphone), les contrôles rétrécissent : cible
        // tactile encore confortable (40 px, au-dessus du minimum WCAG/HIG
        // de 44 px sur l'aire *visuelle* mais avec `shrinkWrap` la zone de
        // tap reste généreuse) tout en laissant plus de carte visible — un
        // cluster de boutons à 44 px prenait ~15 % de la largeur d'un petit
        // écran en portrait.
        final compactControls = screenW < 600;

        return ClipRRect(
          borderRadius: AppRadius.borderLg,
          // Fournit le `PopupState` que `flutter_map_marker_cluster` attend
          // de son contexte (voir la doc de la classe) — sans ce `PopupScope`,
          // le premier clic sur un marqueur plante.
          child: PopupScope(
            popupController: _popupController,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _franceCenter,
                    initialZoom: _franceZoom,
                    // Bornes : la France métropolitaine + outre-mer tiennent
                    // largement dedans, et on évite de laisser quelqu'un se
                    // perdre dans le Pacifique sans repère pour revenir.
                    minZoom: _minZoom,
                    maxZoom: _maxZoom,
                    onMapReady: _onMapReady,
                    // Recharge les points d'intérêt à chaque déplacement (pan/
                    // zoom) quand au moins une catégorie est active — c'est
                    // toujours la zone visible du moment qu'on veut, jamais
                    // celle d'il y a trois glissés.
                    onPositionChanged: (camera, hasGesture) {
                      // L'utilisateur a repris la main (pincement, glissé,
                      // molette) : le retour automatique à la vue d'avant la
                      // fiche n'a plus lieu d'être — il téléporterait ailleurs
                      // quelqu'un qui explore délibérément le quartier.
                      if (hasGesture) _cameraBeforePopup = null;
                      if (widget.activePoiCategories.isNotEmpty) {
                        _schedulePoiFetch();
                      }
                    },
                    // Un clic dans le vide referme la fiche ouverte (sinon
                    // c'est au paquet de popup de le faire, ce qu'il ne fait
                    // pas tout seul sur un simple tap de fond de carte).
                    onTap: (_, _) => _closePopup(),
                    interactionOptions: const InteractionOptions(
                      // Molette + pincement + glisser. La rotation est
                      // retirée : une carte de recherche penchée n'aide
                      // personne, et le geste à deux doigts la déclenchait
                      // par accident.
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: _layer.baseUrl,
                      userAgentPackageName: 'fr.habitafrance.app',
                      // Voir la doc de `_baseTiles` : une tuile qui échoue ou
                      // qui devient obsolète en plein zoom ne doit pas remonter
                      // en exception non interceptée.
                      tileProvider: _baseTiles,
                      // Le fond IGN « Plan » est clair. En thème sombre,
                      // l'écran entier bascule sauf ce rectangle : on
                      // l'assombrit au lieu de laisser une dalle blanche
                      // éblouissante au milieu. Les photos aériennes
                      // (Satellite) ne sont volontairement PAS inversées —
                      // une photo réelle « inversée » devient psychédélique,
                      // pas sombre.
                      tileBuilder:
                          _layer.invertInDark &&
                              AppColors.scheme.brightness == Brightness.dark
                          ? _darkTileBuilder
                          : null,
                    ),
                    if (_layer == _MapBaseLayer.relief)
                      Opacity(
                        opacity: 0.45,
                        child: TileLayer(
                          urlTemplate: _reliefOverlayUrl,
                          userAgentPackageName: 'fr.habitafrance.app',
                          tileProvider:
                              _reliefTiles ??= NetworkTileProvider(
                                silenceExceptions: true,
                                abortObsoleteRequests: false,
                              ),
                        ),
                      ),
                    if (_pois.isNotEmpty)
                      MarkerLayer(
                        // Jamais clustérés avec les annonces (données
                        // externes, sémantique différente) — et jamais entre
                        // elles non plus : au zoom où ils apparaissent
                        // (≥ [_poiMinZoom]), leur nombre reste modeste
                        // (`MapPoiService._limitPerCategory`).
                        markers: [
                          for (final poi in _pois)
                            Marker(
                              point: LatLng(poi.lat, poi.lon),
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              child: _PoiDot(poi: poi),
                            ),
                        ],
                      ),
                    // Le tracé de l'itinéraire (voir « Itinéraire » dans une
                    // fiche) — au-dessus du fond/des POI, sous les épingles
                    // d'annonces : la ligne ne doit jamais cacher un marqueur.
                    if (_activeRoute != null)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _activeRoute!.points,
                            color: AppColors.primary,
                            strokeWidth: 5,
                            borderColor: AppColors.surfaceContainerLowest,
                            borderStrokeWidth: 1.5,
                          ),
                        ],
                      ),
                    if (_activeRoute != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _activeRoute!.origin,
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            child: const _RouteOriginDot(),
                          ),
                        ],
                      ),
                    MarkerClusterLayerWidget(
                      options: MarkerClusterLayerOptions(
                        // Rayon de regroupement en pixels : deux biens à
                        // moins de 45 px l'un de l'autre se fondent en une
                        // pastille.
                        maxClusterRadius: 45,
                        size: const Size(44, 44),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(50),
                        maxZoom: 17,
                        // Clic sur un groupe → la carte zoome sur son
                        // contenu. C'est le geste attendu, et il évite
                        // d'ouvrir une liste de 40 biens dans une bulle.
                        zoomToBoundsOnClick: true,
                        markers: markers,
                        builder: (context, ms) =>
                            _ClusterBubble(count: ms.length),
                        // Un marqueur seul (pas un cluster) : en plus d'ouvrir
                        // sa fiche (géré par `popupOptions` ci-dessous), on
                        // recentre et zoome la carte pile sur cet immeuble —
                        // « montrer où est l'immeuble », pas seulement en
                        // parler dans une fiche.
                        // ⚠️ Le recentrage maison du paquet doit rester
                        // DÉSACTIVÉ : son animation appelle
                        // `move(point, mapCamera.zoom)` à chaque frame, en
                        // relisant le zoom d'avant le clic — elle écrasait
                        // donc systématiquement notre `move(point,
                        // _detailZoom)` et le clic sur une épingle ne zoomait
                        // jamais. On centre nous-mêmes, avec le zoom voulu.
                        centerMarkerOnClick: false,
                        onMarkerTap: (marker) {
                          if (!_ready) return;
                          final key = (marker.key as ValueKey).value as String;
                          final group = _groupsByKey[key];
                          if (group == null) return;
                          // On note d'où l'on vient AVANT de plonger : la
                          // croix de la fiche ramènera exactement ici.
                          _rememberCamera();
                          final p = group.position;
                          _moveToBienAvecFiche(
                            LatLng(p.lat, p.lon),
                            nbAnnonces: group.items.length,
                          );
                        },
                        popupOptions: PopupOptions(
                          popupController: _popupController,
                          // Au-dessus du marqueur — « les cartes en cima do
                          // imóvel » demandé : pas une position fixe à
                          // l'écran, celle-ci suit le point sur la carte.
                          popupSnap: PopupSnap.markerTop,
                          popupBuilder: (context, marker) {
                            final key =
                                (marker.key as ValueKey).value as String;
                            final group = _groupsByKey[key];
                            if (group == null) return const SizedBox.shrink();
                            final width = screenW < 360 ? screenW - 32 : 300.0;
                            // Un seul bien à cette adresse → fiche simple,
                            // inchangée. Plusieurs chambres du même immeuble →
                            // hero-carrousel (voir `ListingMapHeroCard`).
                            if (group.items.length == 1) {
                              return ListingMapCard(
                                item: group.items.single,
                                maxWidth: width,
                                onClose: _closePopup,
                                onOpen: () => _openItem(group.items.single),
                                onItineraire: () =>
                                    _startItineraire(group.items.single),
                              );
                            }
                            return ListingMapHeroCard(
                              items: group.items,
                              controller: _heroControllerFor(group),
                              maxWidth: width,
                              onClose: _closePopup,
                              onOpen: _openItem,
                              onItineraire: _startItineraire,
                            );
                          },
                        ),
                      ),
                    ),
                    // Attribution rendue par flutter_map en `flutter/material`
                    // → thème legacy de l'app (surface/texte clair ou sombre).
                    LegacyMaterialScope(
                      material: false,
                      child: RichAttributionWidget(
                        alignment: AttributionAlignment.bottomRight,
                        attributions: [
                          TextSourceAttribution('IGN — Géoplateforme'),
                        ],
                      ),
                    ),
                  ],
                ),

                // Compteur (gauche) + message d'aide (centre) sur UNE seule
                // ligne, au même niveau — pas deux rangées superposées. Le
                // dernier `SizedBox` réserve la largeur des contrôles de
                // droite (calculée dans un `Row`, pas devinée en absolu) pour
                // que le message centré ne coure jamais sous eux.
                //
                // `height` explicite (pas seulement `top`) : sans borne de
                // hauteur, `Positioned` donne à `Expanded` une contrainte
                // verticale lâche-infinie, que `_HintBanner` (qui utilise
                // `IntrinsicHeight` pour que son X occupe toute sa hauteur)
                // ne sait pas résoudre — dégénère en calculs de layout
                // absurdes (`RenderFlex` signalé « overflow » à tort).
                Positioned(
                  top: AppSpacing.sm,
                  left: AppSpacing.sm,
                  // Hauteur explicite (voir plus haut) : de quoi loger les
                  // 3 lignes maximum du message d'aide.
                  right: AppSpacing.sm,
                  height: 72,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MapPill(
                        child: Text(
                          _compteur(placeables.length, sansPosition),
                          style: AppTypography.labelSm.copyWith(
                            color: AppColors.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      // Seulement tant que rien n'a été tapé ni fermé (une
                      // fois la recherche utilisée, ce message ne redirait que
                      // ce que l'utilisateur vient de faire) **et** qu'il
                      // reste assez de place entre le compteur et les
                      // contrôles : sur un téléphone étroit, les deux à eux
                      // seuls ne laissent pas de quoi écrire quoi que ce soit
                      // de lisible — mieux vaut ne rien montrer qu'un
                      // fragment de phrase coincé entre deux pastilles.
                      //
                      // Masqué aussi tant qu'une fiche est ouverte
                      // (`_HintWhenNoPopup`) : la fiche s'ouvre AU-DESSUS du
                      // marqueur, donc vers le haut de la carte, et se
                      // retrouvait coincée sous ce bandeau (posé par-dessus
                      // la carte dans le `Stack`).
                      if (widget.searchQuery.isEmpty &&
                          !_hintDismissed &&
                          screenW >= 480)
                        Expanded(
                          // `Align(topCenter)`, pas `Center` : la pastille du
                          // compteur, à gauche, est collée au sommet de la
                          // ligne (`CrossAxisAlignment.start`) — un `Center`
                          // ici centrerait le bandeau sur les 72 px de
                          // hauteur réservés aux 3 lignes possibles du texte,
                          // le décalant visiblement plus bas que le compteur
                          // dès qu'il tient sur une seule ligne.
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: _HintWhenNoPopup(
                              child: _HintBanner(
                                text:
                                    'Recherchez une ville, une adresse ou une '
                                    'région, ou affinez avec les filtres.',
                                onClose: () =>
                                    setState(() => _hintDismissed = true),
                              ),
                            ),
                          ),
                        ),
                      SizedBox(
                        width:
                            _ControlSize.of(compactControls).width +
                            AppSpacing.sm,
                      ),
                    ],
                  ),
                ),

                // Tous les contrôles de la carte, à droite, empilés : le
                // sélecteur de style (Plan/Satellite/Relief) en haut, puis —
                // juste en-dessous, toujours du même côté — le zoom et les
                // témoins d'état (géocodage, points d'intérêt). Un seul
                // endroit à regarder plutôt que des commandes éparpillées aux
                // quatre coins.
                Positioned(
                  top: AppSpacing.sm,
                  right: AppSpacing.sm,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _LayerSwitcher(
                        value: _layer,
                        compact: compactControls,
                        onChanged: _setLayer,
                      ),
                      SizedBox(height: compactControls ? AppSpacing.xs : AppSpacing.sm),
                      _ZoomControls(
                        compact: compactControls,
                        onZoomIn: () => _zoomBy(1),
                        onZoomOut: () => _zoomBy(-1),
                      ),
                      if (_geocoding) ...[
                        const SizedBox(height: AppSpacing.xs),
                        _MapPill(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                'Recherche du lieu…',
                                style: AppTypography.labelSm,
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (widget.activePoiCategories.isNotEmpty &&
                          _map.camera.zoom < _poiMinZoom) ...[
                        const SizedBox(height: AppSpacing.xs),
                        _MapPill(
                          child: Text(
                            'Zoomez pour voir les points',
                            style: AppTypography.labelSm,
                          ),
                        ),
                      ] else if (_loadingPois) ...[
                        const SizedBox(height: AppSpacing.xs),
                        _MapPill(
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (placeables.isEmpty)
                  Center(
                    child: IgnorePointer(
                      child: _MapPill(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xs),
                          child: Text(
                            widget.searchQuery.isNotEmpty ||
                                    !widget.filter.isEmpty
                                ? 'Aucune annonce à afficher ici.'
                                : 'Aucune annonce localisée pour le moment.',
                            style: AppTypography.bodyMd,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),

                // Bandeau de résultat d'itinéraire — bas de carte, au-dessus
                // de l'attribution IGN (bottom-right) mais sans la recouvrir
                // (largeur plafonnée par `_MapPill`/`_RoutePanel`).
                if (_activeRoute != null)
                  Positioned(
                    left: AppSpacing.sm,
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Center(
                      child: _RoutePanel(
                        route: _activeRoute!,
                        originLabel: _routeOriginLabel,
                        computing: _computingRoute,
                        onProfileChanged: _changeRouteProfile,
                        onClose: _closeItinerary,
                      ),
                    ),
                  )
                else if (_computingRoute)
                  Positioned(
                    left: AppSpacing.sm,
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Center(
                      child: _MapPill(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              "Calcul de l'itinéraire…",
                              style: AppTypography.labelSm,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _compteur(int places, int sansPosition) {
    final base = places == 1
        ? '1 bien sur la carte'
        : '$places biens sur la carte';
    if (sansPosition == 0) return base;
    // On le dit plutôt que de laisser croire que la carte est exhaustive : un
    // bien sans adresse géocodable n'est pas plaçable, il reste dans la liste.
    final s = sansPosition == 1
        ? '1 sans adresse localisée'
        : '$sansPosition sans adresse localisée';
    return '$base · $s';
  }
}

/// Affiche [child] seulement quand **aucune fiche** n'est ouverte sur la
/// carte. Doit vivre sous le `PopupScope` (c'est lui qui fournit le
/// `PopupState` écouté ici).
class _HintWhenNoPopup extends StatelessWidget {
  final Widget child;
  const _HintWhenNoPopup({required this.child});

  @override
  Widget build(BuildContext context) {
    final ouvert =
        PopupState.maybeOf(context)?.selectedMarkers.isNotEmpty ?? false;
    return ouvert ? const SizedBox.shrink() : child;
  }
}

/// Les annonces d'un même immeuble, réunies sous un seul marqueur — voir
/// « Un marqueur par IMMEUBLE » dans la doc de [ListingsMapView]. [items]
/// n'est jamais vide (construit uniquement à partir de biens plaçables).
class _MapGroup {
  final int immeubleId;
  final List<ListingItem> items;
  _MapGroup({required this.immeubleId, required this.items});

  /// Toutes les annonces du groupe partagent la position de leur immeuble.
  ({double lat, double lon}) get position => items.first.position!;

  String get mapKey => 'groupe-immeuble-$immeubleId';

  bool get isColocation => items.first is ChambreListing;
}

/// Style de fond de carte proposé par le sélecteur. Chaque valeur porte son
/// URL de tuiles IGN (Géoplateforme, `data.geopf.fr`, gratuites sans clé) —
/// vérifiées par un `curl` avant intégration (voir le commit).
enum _MapBaseLayer {
  /// Plan vectorisé IGN — le défaut, lisible à toutes les échelles.
  plan(
    label: 'Plan',
    icon: Icons.map_outlined,
    baseUrl:
        'https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile'
        '&LAYER=GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2&STYLE=normal'
        '&TILEMATRIXSET=PM&FORMAT=image/png&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}',
    invertInDark: true,
  ),

  /// Photographies aériennes IGN.
  satellite(
    label: 'Satellite',
    icon: Icons.satellite_alt_outlined,
    baseUrl:
        'https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile'
        '&LAYER=ORTHOIMAGERY.ORTHOPHOTOS&STYLE=normal'
        '&TILEMATRIXSET=PM&FORMAT=image/jpeg&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}',
    // Une photo aérienne inversée est illisible : on ne la fonce pas.
    invertInDark: false,
  ),

  /// Plan + estompage des reliefs (l'overlay est ajouté séparément, voir
  /// [_reliefOverlayUrl] et son usage dans `build`).
  relief(
    label: 'Relief',
    icon: Icons.terrain_outlined,
    baseUrl:
        'https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile'
        '&LAYER=GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2&STYLE=normal'
        '&TILEMATRIXSET=PM&FORMAT=image/png&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}',
    invertInDark: true,
  );

  final String label;
  final IconData icon;
  final String baseUrl;
  final bool invertInDark;
  const _MapBaseLayer({
    required this.label,
    required this.icon,
    required this.baseUrl,
    required this.invertInDark,
  });
}

/// Estompage des reliefs (grille NB + alpha) — posé en surimpression sur le
/// Plan pour le style « Relief ». Distinct par nature d'un fond de carte : on
/// ne le voit qu'à travers une autre couche, jamais seul.
const String _reliefOverlayUrl =
    'https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile'
    '&LAYER=IGNF_ELEVATION.ELEVATIONGRIDCOVERAGE.SHADOW&STYLE=normal'
    '&TILEMATRIXSET=PM&FORMAT=image/png&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}';

/// Assombrit les tuiles en thème sombre : inversion de luminosité + rotation
/// de teinte, la recette habituelle pour obtenir un fond nuit à partir d'un
/// fond jour. Le texte de la carte reste lisible et les couleurs (eau, forêt)
/// restent reconnaissables.
Widget _darkTileBuilder(BuildContext context, Widget tile, TileImage image) {
  return ColorFiltered(
    colorFilter: const ColorFilter.matrix(<double>[
      -0.6, -0.2, -0.2, 0, 255, //
      -0.2, -0.6, -0.2, 0, 255, //
      -0.2, -0.2, -0.6, 0, 255, //
      0, 0, 0, 1, 0, //
    ]),
    child: tile,
  );
}

/// Le sélecteur de style de fond — un bouton rond qui ouvre un petit menu.
/// `PopupMenuButton` plutôt qu'un `OverlayPortal` maison : c'est un contrôle
/// secondaire (3 choix), le widget Material standard suffit, est accessible
/// au clavier, et ne demande aucune gestion d'ancrage à la main.
class _LayerSwitcher extends StatelessWidget {
  final _MapBaseLayer value;
  final ValueChanged<_MapBaseLayer> onChanged;

  /// Écran < 600 px : bouton resserré (voir `_ControlSize`).
  final bool compact;

  const _LayerSwitcher({
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final size = _ControlSize.of(compact);
    return _MapPill(
      padding: EdgeInsets.zero,
      // `minHeight: 0` : la pastille ne doit rien ajouter à la dimension
      // décidée par `_ControlSize` (sinon le bouton de fond de carte était
      // plus haut que ceux du zoom, juste en-dessous).
      minHeight: 0,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: PopupMenuButton<_MapBaseLayer>(
          tooltip: 'Fond de carte',
          initialValue: value,
          onSelected: onChanged,
          padding: EdgeInsets.zero,
          icon: Icon(value.icon, size: size.icon, color: AppColors.onSurface),
          itemBuilder: (context) => [
            for (final l in _MapBaseLayer.values)
              PopupMenuItem(
                value: l,
                child: Row(
                  children: [
                    Icon(l.icon, size: 18, color: AppColors.onSurfaceVariant),
                    const SizedBox(width: AppSpacing.sm),
                    Text(l.label, style: AppTypography.bodyMd),
                    if (l == value) ...[
                      const Spacer(),
                      Icon(Icons.check, size: 16, color: AppColors.primary),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Boutons + / − de zoom, empilés verticalement (convention universelle des
/// applications cartographiques).
class _ZoomControls extends StatelessWidget {
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  /// Écran < 600 px : boutons resserrés (voir `_ControlSize`).
  final bool compact;

  const _ZoomControls({
    required this.onZoomIn,
    required this.onZoomOut,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final size = _ControlSize.of(compact);
    return _MapPill(
      padding: EdgeInsets.zero,
      minHeight: 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ZoomButton(
            icon: Icons.add,
            tooltip: 'Zoomer',
            onTap: onZoomIn,
            size: size,
          ),
          Container(
            height: 1,
            width: size.width,
            color: AppColors.outlineVariant,
          ),
          _ZoomButton(
            icon: Icons.remove,
            tooltip: 'Dézoomer',
            onTap: onZoomOut,
            size: size,
          ),
        ],
      ),
    );
  }
}

class _ZoomButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final _ControlSize size;
  const _ZoomButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Icon(icon, size: size.icon, color: AppColors.onSurface),
        ),
      ),
    );
  }
}

/// Dimensions des contrôles de carte (sélecteur de fond, zoom).
///
/// Calées sur la taille des boutons d'outils de **cartes.gouv.fr**
/// (l'explorateur cartographique de l'IGN) — la référence demandée : des
/// carrés nets d'environ 40 px, ni la pilule à 280 px d'avant le correctif de
/// `_MapPill`, ni les 28-32 px « discrets » qu'on avait resserrés entre
/// temps. `_standard` reprend `AppButtonSizes.small.height` (36, déjà le plus
/// petit gabarit du système de boutons de l'app — voir `app_button_sizes.dart`)
/// **+ 4 px** de respiration propres aux icônes seules (pas de libellé à
/// caler dessus) ; `_compact` retombe pile sur ces 36 px sous 600 px de large.
class _ControlSize {
  final double width;
  final double height;
  final double icon;
  const _ControlSize._({
    required this.width,
    required this.height,
    required this.icon,
  });

  static const _standard = _ControlSize._(width: 40, height: 40, icon: 20);
  static const _compact = _ControlSize._(width: 36, height: 36, icon: 18);

  static _ControlSize of(bool compact) => compact ? _compact : _standard;
}

/// L'épingle d'une annonce — purement visuelle (voir `_markerFor`).
/// Colocation et Location se distinguent par l'icône, comme dans la liste.
class _PinIcon extends StatelessWidget {
  final bool colocation;

  /// Nombre de chambres du groupe si > 1 (voir `_MapGroup`) — affiché en
  /// pastille sur l'épingle, pour savoir avant de cliquer qu'il y a plusieurs
  /// chambres à cette adresse.
  final int? count;

  const _PinIcon({required this.colocation, this.count});

  @override
  Widget build(BuildContext context) {
    final label = colocation ? 'Colocation' : 'Location';
    final fullLabel = count != null ? '$label ($count chambres)' : label;
    // Le `Tooltip` n'intercepte pas le tap simple (seulement survol/appui
    // long) : il ne fait donc pas obstacle à la détection de clic du calque
    // de marqueurs, contrairement à un `GestureDetector` (voir la doc de
    // `_markerFor`).
    return Tooltip(
      message: fullLabel,
      child: Semantics(
        label: fullLabel,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLowest,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.shadowTint.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    colocation
                        ? Icons.groups_outlined
                        : Icons.apartment_outlined,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ),
                if (count != null)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      constraints: const BoxConstraints(minWidth: 16),
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: AppRadius.borderFull,
                        border: Border.all(
                          color: AppColors.surfaceContainerLowest,
                        ),
                      ),
                      child: Text(
                        '$count',
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onPrimary,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            // La petite pointe qui fait « épingle » et désigne le point.
            CustomPaint(
              size: const Size(10, 8),
              painter: _PinTip(color: AppColors.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinTip extends CustomPainter {
  final Color color;
  const _PinTip({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PinTip old) => old.color != color;
}

/// Un point d'intérêt (« Filtres carte ») — un simple disque coloré par
/// catégorie ([MapPoiCategory.color]), délibérément plus discret que
/// [_PinIcon] : ce sont des données externes de contexte, pas des annonces,
/// elles ne doivent jamais rivaliser visuellement avec elles. Purement
/// visuel comme [_PinIcon] (voir sa doc) — aucun `GestureDetector`, un
/// `Tooltip` porte le nom au survol/appui long sans intercepter le tap.
class _PoiDot extends StatelessWidget {
  final MapPoiItem poi;
  const _PoiDot({required this.poi});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: poi.name,
      child: Container(
        decoration: BoxDecoration(
          color: poi.category.color,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.surfaceContainerLowest, width: 2),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadowTint.withValues(alpha: 0.25),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(poi.category.icon, size: 13, color: Colors.white),
      ),
    );
  }
}

/// La pastille d'un groupe de points. Le nombre est le seul contenu utile :
/// c'est lui qui dit s'il vaut la peine de zoomer.
class _ClusterBubble extends StatelessWidget {
  final int count;
  const _ClusterBubble({required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.onPrimary, width: 2),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppTypography.labelMd.copyWith(
          // Jamais de blanc en dur sur une couleur d'accent : en thème sombre
          // l'accent s'éclaircit et le texte posé dessus doit foncer.
          color: AppColors.onPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Le point de départ d'un itinéraire — un disque plein distinct des épingles
/// d'annonces (qui restent le repère « destination »), sans icône : au zoom
/// où on lit un trajet, un simple point suffit à dire « ça part d'ici ».
class _RouteOriginDot extends StatelessWidget {
  const _RouteOriginDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.surfaceContainerLowest, width: 3),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.3),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

/// Le bandeau de résultat d'un itinéraire (bas de carte) — distance, durée,
/// point de départ, bascule voiture/à pied et fermeture. `computing` grise le
/// bouton actif le temps d'un recalcul de profil (les métriques affichées
/// restent celles du profil précédent jusqu'à la réponse — pas de flash à vide).
class _RoutePanel extends StatelessWidget {
  final RouteResult route;
  final String? originLabel;
  final bool computing;
  final ValueChanged<RouteProfile> onProfileChanged;
  final VoidCallback onClose;

  const _RoutePanel({
    required this.route,
    required this.originLabel,
    required this.computing,
    required this.onProfileChanged,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return _MapPill(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final profile in RouteProfile.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: Tooltip(
                message: profile.label,
                child: InkWell(
                  borderRadius: AppRadius.borderFull,
                  onTap: computing || profile == route.profile
                      ? null
                      : () => onProfileChanged(profile),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: profile == route.profile
                          ? AppColors.primaryFixed
                          : null,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      profile.icon,
                      size: 18,
                      color: profile == route.profile
                          ? AppColors.onPrimaryFixed
                          : AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          Container(
            height: 24,
            width: 1,
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            color: AppColors.outlineVariant,
          ),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${route.distanceLabel} · ${route.durationLabel}',
                  style: AppTypography.labelMd.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (originLabel != null)
                  Text(
                    'Depuis $originLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Tooltip(
            message: "Fermer l'itinéraire",
            child: InkWell(
              borderRadius: AppRadius.borderFull,
              onTap: onClose,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close,
                  size: 18,
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Le message d'aide du haut de carte — fermable par un **X qui occupe toute
/// la hauteur** du bandeau (pas une petite icône dans un coin) : bande de
/// droite entièrement cliquable, cible plus généreuse et plus visible qu'un
/// bouton ponctuel. Posé dans un `Expanded`/`Center` par l'appelant (voir
/// `build`), donc pas de `maxWidth` ici : le texte s'enroule tout seul dans
/// l'espace qu'on lui laisse entre le compteur et les contrôles.
/// Le message d'aide, posé sur la carte à côté du compteur.
///
/// Sa largeur est **plafonnée** ([_maxWidth]) : sans plafond, le `Row` interne
/// laissait la phrase filer sur une seule ligne et le bandeau traversait toute
/// la carte pour une aide qui n'est que secondaire. Bornée, la phrase s'enroule
/// et le cadre épouse le texte.
class _HintBanner extends StatelessWidget {
  final String text;
  final VoidCallback onClose;
  const _HintBanner({required this.text, required this.onClose});

  static const _maxWidth = 380.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 36, maxWidth: _maxWidth),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest.withValues(alpha: 0.94),
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // `Flexible`, pas un enfant nu : un `Text` non contraint dans un
            // `Row` prend la largeur nécessaire pour tenir sur **une seule**
            // ligne (débordement garanti sur une phrase de cette longueur) —
            // il lui faut une largeur bornée pour s'enrouler.
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    text,
                    // Borné : sur un écran étroit (le bandeau n'apparaît qu'à
                    // partir de 480 px, mais le compteur lui grignote de la
                    // place) la phrase est tronquée plutôt que de déborder de
                    // la hauteur allouée à la ligne.
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
            Tooltip(
              message: 'Fermer',
              child: InkWell(
                onTap: onClose,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(AppRadius.md),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: AppColors.outlineVariant),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.close,
                    size: 16,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Petite étiquette flottante posée sur la carte (compteur, état, contrôles).
///
/// ⚠️ **Pas d'`alignment` sur le `Container`** : posé dans un `Row` (donc avec
/// une largeur non bornée), un `Container` aligné s'étire jusqu'à sa contrainte
/// maximale — ici [maxWidth] — et la pastille faisait 280 px de large quel que
/// soit son contenu (un compteur de trois mots, un bouton de 34 px…). Le
/// centrage vertical est obtenu par le `Row` interne, qui lui se contente de la
/// largeur de son enfant.
class _MapPill extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  /// Hauteur plancher. 36 px pour les étiquettes de texte (lisibilité et
  /// alignement entre elles) ; 0 pour les contrôles, dont la dimension est
  /// donnée par [_ControlSize] et ne doit pas être gonflée par la pastille.
  final double minHeight;

  /// Largeur plafond — au-delà, le texte passe à la ligne plutôt que de
  /// traverser la carte.
  static const _maxWidth = 280.0;

  const _MapPill({
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    this.minHeight = 36,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: minHeight, maxWidth: _maxWidth),
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest.withValues(alpha: 0.94),
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      // `mainAxisSize.min` : la pastille épouse son contenu. `Flexible` :
      // un texte long s'enroule dans [maxWidth] au lieu de déborder.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Flexible(child: child)],
      ),
    );
  }
}
