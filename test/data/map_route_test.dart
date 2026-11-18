import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/models/map_route.dart';
import 'package:latlong2/latlong.dart';

RouteResult _route({required double distance, required double duration}) =>
    RouteResult(
      points: const [LatLng(48.85, 2.35), LatLng(48.86, 2.36)],
      distanceMeters: distance,
      durationSeconds: duration,
      profile: RouteProfile.voiture,
      origin: const LatLng(48.85, 2.35),
      destination: const LatLng(48.86, 2.36),
    );

void main() {
  group('RouteResult.distanceLabel', () {
    test('sous 1 km, arrondi à la centaine de mètres', () {
      expect(_route(distance: 850, duration: 0).distanceLabel, '900 m');
      expect(_route(distance: 40, duration: 0).distanceLabel, '0 m');
    });

    test('au-delà de 1 km, en kilomètres avec une décimale', () {
      expect(_route(distance: 2976.7, duration: 0).distanceLabel, '3,0 km');
      expect(_route(distance: 12345, duration: 0).distanceLabel, '12,3 km');
    });
  });

  group('RouteResult.durationLabel', () {
    test('sous l\'heure, en minutes', () {
      expect(_route(distance: 0, duration: 545.7).durationLabel, '9 min');
    });

    test('à partir d\'une heure, « X h » ou « X h MM »', () {
      expect(_route(distance: 0, duration: 3600).durationLabel, '1 h');
      expect(_route(distance: 0, duration: 4320).durationLabel, '1 h 12');
    });
  });
}
