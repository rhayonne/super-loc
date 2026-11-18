import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/my_app.dart';

void main() {
  group('routeForRecoverySession', () {
    test('invité non activé (needs_completion) → fin d\'inscription', () {
      expect(
        routeForRecoverySession(needsCompletion: true),
        RecoveryRoute.completerInscription,
      );
    });

    test('compte déjà activé (« Mot de passe oublié ») → nouveau mot de passe',
        () {
      expect(
        routeForRecoverySession(needsCompletion: false),
        RecoveryRoute.resetPassword,
      );
    });
  });
}
