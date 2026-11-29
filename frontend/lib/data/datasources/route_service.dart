import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:habitafrance/data/models/map_route.dart';

/// Calcul d'itinéraire via **IGN Géoplateforme** (`data.geopf.fr/navigation/
/// itineraire`) — même famille de services publics, sans clé, CORS ouvert
/// (`Access-Control-Allow-Origin: *`, vérifié par `curl` avant intégration)
/// que `AddressSearchService` (géocodage) et les couches de tuiles IGN.
/// `resource=bdtopo-osrm` : le graphe routier officiel de l'IGN (BD TOPO),
/// à la fois pour la voiture et le piéton.
class RouteService {
  static const _endpoint = 'https://data.geopf.fr/navigation/itineraire';

  /// Best-effort : une panne réseau ou une adresse hors couverture renvoie
  /// `null` plutôt que de casser l'affichage de la carte (même posture que
  /// `AddressSearchService`/`MapPoiService`).
  static Future<RouteResult?> fetch({
    required LatLng origin,
    required LatLng destination,
    RouteProfile profile = RouteProfile.voiture,
  }) async {
    final uri = Uri.parse(_endpoint).replace(
      queryParameters: {
        'resource': 'bdtopo-osrm',
        // [lon,lat] : convention GeoJSON de l'API, l'inverse de l'ordre
        // « latitude, longitude » — même piège que `AddressSuggestion`.
        'start': '${origin.longitude},${origin.latitude}',
        'end': '${destination.longitude},${destination.latitude}',
        'profile': profile.apiValue,
        'optimization': 'fastest',
      },
    );

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final coords =
          ((data['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
      final points = <LatLng>[
        for (final c in coords)
          if (c is List && c.length >= 2)
            LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      if (points.isEmpty) return null;

      return RouteResult(
        points: points,
        distanceMeters: (data['distance'] as num?)?.toDouble() ?? 0,
        durationSeconds: (data['duration'] as num?)?.toDouble() ?? 0,
        profile: profile,
        origin: origin,
        destination: destination,
      );
    } catch (_) {
      return null;
    }
  }
}
