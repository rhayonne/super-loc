import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/user_location_service.dart';

void main() {
  // Aucun plugin natif `geolocator` n'est enregistré sous `flutter test` —
  // chaque appel à la plateforme y lève une `MissingPluginException`. C'est
  // exactement le genre de panne que `UserLocationService` doit absorber
  // (best-effort, même posture que `AddressSearchService`/`MapPoiService`) :
  // ce test verrouille qu'aucune exception ne s'échappe jamais vers l'appelant
  // (le dialogue « D'où partez-vous ? » ne doit jamais planter, juste afficher
  // un message d'échec).
  test(
    'getCurrentPosition() absorbe l\'absence de plugin natif, ne lève jamais',
    () async {
      final result = await UserLocationService.getCurrentPosition();
      expect(result.isSuccess, isFalse);
      expect(result.failure, isNotNull);
    },
  );
}
