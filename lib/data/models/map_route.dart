import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

/// Mode de déplacement pour un calcul d'itinéraire (« Itinéraire » sur la
/// carte) — reflète les profils acceptés par l'API IGN Géoplateforme
/// `navigation/itineraire` (voir [RouteService]).
enum RouteProfile {
  voiture(
    label: 'En voiture',
    icon: Icons.directions_car_outlined,
    apiValue: 'car',
  ),
  pied(
    label: 'À pied',
    icon: Icons.directions_walk_outlined,
    apiValue: 'pedestrian',
  );

  final String label;
  final IconData icon;
  final String apiValue;

  const RouteProfile({
    required this.label,
    required this.icon,
    required this.apiValue,
  });
}

/// Résultat d'un calcul d'itinéraire — le tracé à dessiner sur la carte plus
/// les métriques affichées dans le bandeau (distance/durée).
class RouteResult {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final RouteProfile profile;
  final LatLng origin;
  final LatLng destination;

  const RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.profile,
    required this.origin,
    required this.destination,
  });

  /// « 3,2 km » / « 850 m » — arrondi à la centaine sous 1 km (une précision
  /// au mètre près n'a aucun sens pour un trajet).
  String get distanceLabel {
    if (distanceMeters >= 1000) {
      return '${(distanceMeters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
    }
    final rounded = (distanceMeters / 100).round() * 100;
    return '$rounded m';
  }

  /// « 1 h 12 » / « 45 min ».
  String get durationLabel {
    final totalMinutes = (durationSeconds / 60).round();
    if (totalMinutes < 60) return '$totalMinutes min';
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')}';
  }
}
