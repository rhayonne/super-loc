import 'dart:convert';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:http/http.dart' as http;
import 'package:habitafrance/data/models/map_poi.dart';

/// Points d'intérêt (« Filtres carte ») via **Overpass API**
/// (`overpass-api.de`) — le service public de requêtes sur les données
/// OpenStreetMap : gratuit, sans clé, CORS ouvert (`Access-Control-Allow-
/// Origin: *`, vérifié par `curl` avant intégration, même démarche que les
/// couches IGN). Aucune donnée du projet n'y transite — seule la zone visible
/// (bbox) est envoyée.
class MapPoiService {
  static const _endpoint = 'https://overpass-api.de/api/interpreter';

  /// Nombre max de points par catégorie — un quartier dense (ex. tous les
  /// arrêts de bus de Paris) ne doit pas noyer la carte ni la requête.
  static const _limitPerCategory = 120;

  /// Interroge Overpass pour [categories] dans [bounds]. Best-effort : une
  /// panne réseau ou un timeout du service public renvoie une liste vide
  /// plutôt que de casser l'affichage de la carte (même posture que
  /// `AddressSearchService`).
  ///
  /// ⚠️ **Un `out` par catégorie, jamais un `out` global partagé.** Une
  /// première version faisait tenir toutes les catégories choisies dans UNE
  /// seule paire de parenthèses suivie d'un unique `out center 120` — la
  /// limite s'appliquait donc au total combiné, pas par catégorie malgré ce
  /// que dit son nom (`_limitPerCategory`). Dans une ville, « Points
  /// d'intérêt » (pharmacies, restaurants, cafés, banques, écoles…) est bien
  /// plus abondant que les arrêts de transport : le cache à 120 se remplissait
  /// avant même d'atteindre un seul arrêt de bus dans le jeu de résultats
  /// (Overpass ordonne `out` par type puis id, pas par ordre d'écriture de la
  /// requête), et « Transports en commun » restait vide alors que la requête
  /// réussissait. Chaque catégorie reçoit maintenant son **jeu de résultats
  /// nommé** (`->.c0`, `->.c1`…) et son propre `out center 120` — 120 points
  /// garantis par catégorie, quelle que soit l'abondance des autres.
  static Future<List<MapPoiItem>> fetch({
    required LatLngBounds bounds,
    required Set<MapPoiCategory> categories,
  }) async {
    if (categories.isEmpty) return const [];

    final bbox =
        '${bounds.south},${bounds.west},${bounds.north},${bounds.east}';
    final query = buildQuery(bbox: bbox, categories: categories);

    try {
      final response = await http
          .post(Uri.parse(_endpoint), body: {'data': query})
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) return const [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final elements = (data['elements'] as List?) ?? const [];
      final items = <MapPoiItem>[];
      for (final raw in elements) {
        final el = raw as Map<String, dynamic>;
        final lat = (el['lat'] as num?)?.toDouble();
        final lon = (el['lon'] as num?)?.toDouble();
        if (lat == null || lon == null) continue;
        final tags = (el['tags'] as Map?)?.cast<String, dynamic>() ?? const {};
        final category = _categoryFor(tags, categories);
        if (category == null) continue;
        items.add(
          MapPoiItem(
            id: el['id'] as int? ?? items.length,
            lat: lat,
            lon: lon,
            name: (tags['name'] as String?)?.trim().isNotEmpty == true
                ? tags['name'] as String
                : category.label,
            category: category,
          ),
        );
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  /// Construit la requête Overpass QL — extrait de [fetch] pour être testable
  /// sans réseau (voir `test/data/map_poi_service_test.dart`).
  static String buildQuery({
    required String bbox,
    required Set<MapPoiCategory> categories,
  }) {
    final list = categories.toList(growable: false);
    final query = StringBuffer('[out:json][timeout:20];');
    for (var i = 0; i < list.length; i++) {
      query.write('(${list[i].queryFor(bbox)})->.c$i;');
    }
    for (var i = 0; i < list.length; i++) {
      query.write('.c$i out center $_limitPerCategory;');
    }
    return query.toString();
  }

  /// Overpass ne renvoie pas la catégorie demandée — on la redéduit des tags
  /// du nœud pour savoir quelle icône/couleur lui donner.
  static MapPoiCategory? _categoryFor(
    Map<String, dynamic> tags,
    Set<MapPoiCategory> requested,
  ) {
    if (requested.contains(MapPoiCategory.supermarche) &&
        tags['shop'] == 'supermarket') {
      return MapPoiCategory.supermarche;
    }
    if (requested.contains(MapPoiCategory.velo) &&
        tags['amenity'] == 'bicycle_rental') {
      return MapPoiCategory.velo;
    }
    if (requested.contains(MapPoiCategory.transport) &&
        (tags['highway'] == 'bus_stop' ||
            tags['amenity'] == 'bus_station' ||
            tags['station'] == 'subway' ||
            const {
              'station',
              'halt',
              'tram_stop',
            }.contains(tags['railway']))) {
      return MapPoiCategory.transport;
    }
    if (requested.contains(MapPoiCategory.pointInteret) &&
        const {
          'pharmacy',
          'restaurant',
          'cafe',
          'bank',
          'post_office',
          'school',
        }.contains(tags['amenity'])) {
      return MapPoiCategory.pointInteret;
    }
    return null;
  }
}
