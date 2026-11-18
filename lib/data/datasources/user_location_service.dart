import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Pourquoi la position n'a pas pu être obtenue — permet à l'UI d'afficher un
/// message précis (« active la localisation », « autorise-la dans les
/// réglages »…) plutôt qu'un échec générique.
enum UserLocationFailure {
  /// Service de localisation coupé au niveau de l'appareil/du navigateur.
  serviceDisabled,

  /// Refusée cette fois — une nouvelle demande pourra réafficher l'invite.
  permissionDenied,

  /// Refusée **définitivement** (« ne plus demander ») : seuls les réglages
  /// système/du navigateur peuvent encore l'autoriser, on ne peut plus la
  /// redemander depuis l'app.
  permissionDeniedForever,

  /// L'appareil n'a pas répondu à temps (GPS froid, intérieur d'un bâtiment…).
  timeout,

  unknown,
}

class UserLocationResult {
  final LatLng? position;
  final UserLocationFailure? failure;

  const UserLocationResult._({this.position, this.failure});

  factory UserLocationResult.success(LatLng position) =>
      UserLocationResult._(position: position);

  factory UserLocationResult.failure(UserLocationFailure failure) =>
      UserLocationResult._(failure: failure);

  bool get isSuccess => position != null;
}

/// Position de l'utilisateur, pour l'itinéraire « depuis ma position » sur la
/// carte des annonces.
///
/// Passe par **`package:geolocator`**, qui gère nativement la demande
/// d'autorisation **selon l'appareil** : invite du navigateur sur le web
/// (`navigator.geolocation`), boîte de dialogue système sur Android/iOS/
/// desktop — aucun code spécifique à écrire par plateforme ici. L'app ajoute
/// juste, en amont, un dialogue de contexte (« pourquoi on la demande »)
/// avant de déclencher cette invite native — voir `showItineraryOriginDialog`.
class UserLocationService {
  static Future<UserLocationResult> getCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return UserLocationResult.failure(UserLocationFailure.serviceDisabled);
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        // Déclenche l'invite native de l'OS/du navigateur — c'est CE point
        // qui affiche « autoriser la localisation ? », adapté à l'appareil.
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return UserLocationResult.failure(
            UserLocationFailure.permissionDenied,
          );
        }
      }
      if (permission == LocationPermission.deniedForever) {
        return UserLocationResult.failure(
          UserLocationFailure.permissionDeniedForever,
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return UserLocationResult.success(
        LatLng(position.latitude, position.longitude),
      );
    } on TimeoutException {
      return UserLocationResult.failure(UserLocationFailure.timeout);
    } catch (_) {
      return UserLocationResult.failure(UserLocationFailure.unknown);
    }
  }
}
