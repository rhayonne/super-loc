import 'package:material_ui/material_ui.dart';

/// Catégories de points d'intérêt affichables sur « Chercher par carte »
/// (bouton « Filtres carte »). Chaque valeur porte son icône/couleur d'affichage
/// **et** le fragment OpenStreetMap (Overpass QL) qui la peuple — la requête et
/// le rendu restent définis au même endroit.
///
/// COMO ADICIONAR UMA CATEGORIA : (1) valor no enum com `overpassTag`/`label`/
/// `icon`/`color` ; (2) [MapPoiCategory.values] alimenta automaticamente le
/// popover [MapPoiFilterButton] et la requête [MapPoiService.fetch].
enum MapPoiCategory {
  /// `shop=supermarket`.
  supermarche(
    label: 'Supermarchés',
    icon: Icons.local_grocery_store_outlined,
    overpassTag: 'node["shop"="supermarket"]',
  ),

  /// Commerces et services de proximité utiles pour juger un quartier
  /// (pharmacie, restaurant, café, banque, poste, école).
  pointInteret(
    label: "Points d'intérêt",
    icon: Icons.place_outlined,
    overpassTag:
        'node["amenity"~"^(pharmacy|restaurant|cafe|bank|post_office|school)\$"]',
  ),

  /// Arrêts de bus/tram, gares et stations de métro.
  transport(
    label: 'Transports en commun',
    icon: Icons.directions_bus_outlined,
    overpassTag:
        'node["highway"="bus_stop"];node["amenity"="bus_station"];'
        'node["railway"~"^(station|halt|tram_stop)\$"];'
        'node["station"="subway"]',
  ),

  /// Stations de vélos en libre-service.
  velo(
    label: 'Stations de vélos',
    icon: Icons.pedal_bike_outlined,
    overpassTag: 'node["amenity"="bicycle_rental"]',
  );

  final String label;
  final IconData icon;

  /// Fragment(s) Overpass QL **sans** la borne `(bbox);` finale — plusieurs
  /// motifs séparés par `;` sont possibles (ex. [transport]).
  final String overpassTag;

  const MapPoiCategory({
    required this.label,
    required this.icon,
    required this.overpassTag,
  });

  /// Couleur d'affichage — distincte de `AppColors.primary` (réservée aux
  /// annonces) pour qu'un point d'intérêt ne se confonde jamais avec un bien.
  Color get color => switch (this) {
    MapPoiCategory.supermarche => const Color(0xFFE07A1F),
    MapPoiCategory.pointInteret => const Color(0xFF8A5CF6),
    MapPoiCategory.transport => const Color(0xFF1F8FE0),
    MapPoiCategory.velo => const Color(0xFF2FA84F),
  };

  /// Le fragment Overpass, bornes appliquées à chaque motif.
  String queryFor(String bbox) {
    final buffer = StringBuffer();
    for (final part in overpassTag.split(';')) {
      buffer.write('$part($bbox);');
    }
    return buffer.toString();
  }
}

/// Un point d'intérêt renvoyé par Overpass (nœud OSM déjà réduit à ce que
/// l'UI affiche).
class MapPoiItem {
  final int id;
  final double lat;
  final double lon;
  final String name;
  final MapPoiCategory category;

  const MapPoiItem({
    required this.id,
    required this.lat,
    required this.lon,
    required this.name,
    required this.category,
  });
}
