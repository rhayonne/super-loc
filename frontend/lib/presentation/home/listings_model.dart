import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_charge.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/filter_state.dart';
import 'package:habitafrance/data/models/immeubles.dart';

/// Ce qui s'affiche dans la recherche d'annonces — **la liste et la carte
/// montrent exactement la même chose**.
///
/// Tout ce fichier est du Dart pur : aucun widget, aucun Supabase. C'est
/// délibéré et c'est le même parti que `messagerie_model.dart`. La règle
/// « les filtres s'appliquent aussi à la carte » n'est alors pas une intention
/// qu'on espère respecter des deux côtés, c'est une conséquence : les deux
/// vues appellent [selectListings]. Et la sélection se teste sans monter un
/// écran ni joindre la base (voir `test/presentation/listings_model_test.dart`).

/// Construit et lit les clés d'identité stables d'une annonce
/// (`ChambreListing.mapKey` / `ImmeubleListing.mapKey`) — **source unique** :
/// c'est ce qui permet à « Voir sur la carte » (bouton d'une fiche détail) de
/// désigner une annonce précise sans dépendre d'une chaîne recopiée à la main
/// des deux côtés.
class ListingKeys {
  ListingKeys._();
  static String chambre(int id) => 'chambre-$id';
  static String immeuble(int id) => 'immeuble-$id';
}

/// Une annonce : soit une **chambre** (colocation, bail individuel), soit un
/// **immeuble entier** (location, bail location).
sealed class ListingItem {
  const ListingItem();

  /// Clé de tri — les deux catégories se mélangent par ordre alphabétique.
  String get sortKey;

  /// Identité stable au sein d'une catégorie (sert de clé de marqueur).
  String get mapKey;

  /// L'immeuble auquel appartient l'annonce — une chambre en colocation
  /// pointe l'immeuble qui la contient, un immeuble entier pointe lui-même.
  /// Sert à regrouper les annonces d'un même bâtiment sous **un seul**
  /// marqueur sur la carte (`ListingsMapView`) : sans ça, plusieurs chambres
  /// d'une même colocation posaient un marqueur chacune au même point,
  /// visuellement indissociables.
  int get immeubleId;

  /// Position sur la carte. Null quand l'adresse n'a pas pu être géocodée :
  /// l'annonce reste dans la liste, mais ne peut pas être placée.
  ({double lat, double lon})? get position;

  /// Ce qui s'affiche dans la fiche compacte (popup carte, aperçu).
  String get title;
  String get subtitle;
  double? get price;

  /// Photos dans l'ordre d'affichage — **même convention que la fiche
  /// détail** (photo principale d'abord, puis le reste, sans doublon) : la
  /// popup de la carte et la page complète montrent la même chose dans le
  /// même ordre.
  List<String> get photos;
}

class ChambreListing extends ListingItem {
  final ChambreModel chambre;

  /// Disponibilité (RPC `chambre_disponibilite`) — posée par
  /// [selectListings] pour que la popup de la carte affiche le même statut
  /// que la carte de la liste. `null` = inconnue (l'appelant retombe alors
  /// sur `chambre.estLoue`).
  final ChambreDisponibiliteModel? disponibilite;

  const ChambreListing(this.chambre, {this.disponibilite});

  @override
  String get sortKey =>
      (chambre.immeubleName ?? chambre.roomName).toLowerCase();

  @override
  String get mapKey => ListingKeys.chambre(chambre.id);

  @override
  int get immeubleId => chambre.immeubleId;

  @override
  ({double lat, double lon})? get position {
    final lat = chambre.immeubleLatitude;
    final lon = chambre.immeubleLongitude;
    return (lat == null || lon == null) ? null : (lat: lat, lon: lon);
  }

  @override
  String get title => chambre.roomName;

  @override
  String get subtitle => [
    chambre.immeubleName,
    chambre.immeubleCity,
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  @override
  double? get price => chambre.prixLoyer;

  @override
  List<String> get photos {
    // Même règle que `chambre_detail_page.dart._orderedPhotos` : la photo
    // principale d'abord si elle fait partie de la liste, sinon la liste
    // telle quelle.
    final main = chambre.mainPhoto;
    if (main == null || !chambre.roomPhotos.contains(main)) {
      return chambre.roomPhotos;
    }
    return [main, ...chambre.roomPhotos.where((p) => p != main)];
  }
}

class ImmeubleListing extends ListingItem {
  final ImmeublesModel immeuble;
  const ImmeubleListing(this.immeuble);

  @override
  String get sortKey => immeuble.name.toLowerCase();

  @override
  String get mapKey => ListingKeys.immeuble(immeuble.id);

  @override
  int get immeubleId => immeuble.id;

  @override
  ({double lat, double lon})? get position {
    final lat = immeuble.latitude;
    final lon = immeuble.longitude;
    return (lat == null || lon == null) ? null : (lat: lat, lon: lon);
  }

  @override
  String get title => immeuble.name;

  @override
  String get subtitle => [
    immeuble.address,
    immeuble.city,
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  @override
  double? get price => immeuble.prixLoyer;

  @override
  List<String> get photos {
    // Même règle que `immeuble_public_detail_page.dart._photos`.
    final out = <String>[];
    final main = immeuble.mainPhoto;
    if (main != null && main.isNotEmpty) out.add(main);
    for (final p in immeuble.commonPhotos) {
      if (p.isNotEmpty && !out.contains(p)) out.add(p);
    }
    return out;
  }
}

/// Tout ce qu'il faut pour décider quoi montrer — chargé une fois par
/// `HomeListingsGrid`, puis passé tel quel à la carte.
class ListingsData {
  final List<ChambreModel> chambres;
  final List<ImmeublesModel> immeubles;
  final Map<int, List<ChambreChargeModel>> chargesMap;
  final Map<int, List<String>> equipMap;
  final Map<int, ChambreDisponibiliteModel> dispoMap;

  /// immeubleId → union des équipements « dans l'annonce » de ses chambres.
  final Map<int, Set<String>> immeubleEquip;

  const ListingsData({
    required this.chambres,
    required this.immeubles,
    required this.chargesMap,
    required this.equipMap,
    required this.dispoMap,
    required this.immeubleEquip,
  });

  static const empty = ListingsData(
    chambres: [],
    immeubles: [],
    chargesMap: {},
    equipMap: {},
    dispoMap: {},
    immeubleEquip: {},
  );
}

/// Vrai si [query] est vide, ou si elle apparaît dans l'un des [champs].
/// Comparaison insensible à la casse ; les champs nuls sont ignorés.
///
/// Le périmètre est celui qu'annonce le libellé de la barre de recherche
/// (« Rechercher : location, ville, région, immeuble, chambre… »). Les deux
/// doivent rester d'accord : une invite qui promet plus que le filtre est un
/// piège.
bool matchesText(String query, List<String?> champs) {
  final text = query.trim().toLowerCase();
  if (text.isEmpty) return true;
  for (final c in champs) {
    if (c != null && c.toLowerCase().contains(text)) return true;
  }
  return false;
}

/// Les champs textuels dans lesquels on cherche, par type d'annonce.
List<String?> chambreSearchFields(ChambreModel c) => [
  c.roomName,
  c.immeubleName,
  c.immeubleAddress,
  c.immeubleCity,
  c.immeubleCodePostal,
  c.immeubleDepartment,
  c.immeubleRegion,
];

List<String?> immeubleSearchFields(ImmeublesModel i) => [
  i.name,
  i.address,
  i.city,
  i.codePostal,
  i.department,
  i.region,
];

bool _matchesChambre(
  ChambreModel c,
  ChambreFilter f,
  String query,
  List<ChambreChargeModel> charges,
  List<String> equip,
  ChambreDisponibiliteModel? dispo,
) {
  if (f.masquerLouees && dispo != null && !dispo.disponible) return false;
  if (f.disponibleAPartirDe != null) {
    if (dispo == null || !dispo.disponibleAvant(f.disponibleAPartirDe!)) {
      return false;
    }
  }

  if (!matchesText(query, chambreSearchFields(c))) return false;

  if (f.equipements.isNotEmpty &&
      !f.equipements.every((name) => equip.contains(name))) {
    return false;
  }

  if (f.city.isNotEmpty) {
    final match =
        c.immeubleCity?.toLowerCase().contains(f.city.toLowerCase()) ?? false;
    if (!match) return false;
  }
  if (f.region.isNotEmpty) {
    final match =
        c.immeubleRegion?.toLowerCase().contains(f.region.toLowerCase()) ??
        false;
    if (!match) return false;
  }
  if (f.department.isNotEmpty) {
    final match =
        c.immeubleDepartment?.toLowerCase().contains(
          f.department.toLowerCase(),
        ) ??
        false;
    if (!match) return false;
  }

  if (f.meuble != null && c.immeubleLocationMeuble != f.meuble) return false;
  if (f.immeubleTypeId != null && c.immeubleTypeId != f.immeubleTypeId) {
    return false;
  }

  if (f.m2Min != null && (c.m2 == null || c.m2! < f.m2Min!)) return false;
  if (f.m2Max != null && (c.m2 == null || c.m2! > f.m2Max!)) return false;

  if (f.prixMin != null && (c.prixLoyer == null || c.prixLoyer! < f.prixMin!)) {
    return false;
  }
  if (f.prixMax != null && (c.prixLoyer == null || c.prixLoyer! > f.prixMax!)) {
    return false;
  }

  if (f.avecCharges != null) {
    final hasInclus = charges.any((ch) => ch.type == 'inclus');
    if (f.avecCharges! && !hasInclus) return false;
    if (!f.avecCharges! && hasInclus) return false;
  }

  return true;
}

bool _matchesImmeuble(
  ImmeublesModel imm,
  ChambreFilter f,
  String query,
  Set<String> equip,
) {
  if (!matchesText(query, immeubleSearchFields(imm))) return false;

  if (f.city.isNotEmpty) {
    if (!(imm.city?.toLowerCase().contains(f.city.toLowerCase()) ?? false)) {
      return false;
    }
  }
  if (f.region.isNotEmpty) {
    if (!(imm.region?.toLowerCase().contains(f.region.toLowerCase()) ??
        false)) {
      return false;
    }
  }
  if (f.department.isNotEmpty) {
    if (!(imm.department?.toLowerCase().contains(f.department.toLowerCase()) ??
        false)) {
      return false;
    }
  }
  if (f.meuble != null && imm.locationMeuble != f.meuble) return false;
  if (f.immeubleTypeId != null && imm.typeId != f.immeubleTypeId) return false;
  if (f.equipements.isNotEmpty && !f.equipements.every(equip.contains)) {
    return false;
  }
  return true;
}

/// **La** sélection d'annonces, partagée par la liste et la carte.
///
/// [searchQuery] filtre le texte ; sur la carte on passe volontairement une
/// chaîne vide et l'on se sert de la requête pour **cadrer** la vue plutôt que
/// pour retrancher des points (voir `ListingsMapView`) — sinon chercher une
/// région ferait disparaître les biens des communes voisines que la carte
/// montre pourtant à l'écran.
List<ListingItem> selectListings({
  required ListingsData data,
  required ChambreFilter filter,
  String searchQuery = '',
  bool showLocation = true,
  bool showColocation = true,
}) {
  final items = <ListingItem>[];

  if (showColocation) {
    for (final c in data.chambres) {
      if (!c.immeubleBailIndividuel) continue;
      if (!_matchesChambre(
        c,
        filter,
        searchQuery,
        data.chargesMap[c.id] ?? const [],
        data.equipMap[c.id] ?? const [],
        data.dispoMap[c.id],
      )) {
        continue;
      }
      items.add(ChambreListing(c, disponibilite: data.dispoMap[c.id]));
    }
  }
  if (showLocation) {
    for (final imm in data.immeubles) {
      if (!imm.bailLocation) continue;
      final equip = data.immeubleEquip[imm.id] ?? const <String>{};
      if (!_matchesImmeuble(imm, filter, searchQuery, equip)) continue;
      items.add(ImmeubleListing(imm));
    }
  }

  items.sort((a, b) => a.sortKey.compareTo(b.sortKey));
  return items;
}
