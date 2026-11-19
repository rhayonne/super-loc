import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/user_manual.dart';

void main() {
  group('manualUri', () {
    test('relatif à la base de l\'app (préfixe GitHub Pages conservé)', () {
      final base = Uri.parse('https://exemple.github.io/super-loc/profile');
      expect(manualUri(kManualIndexPage, base).toString(),
          'https://exemple.github.io/super-loc/manual/index.html');
      expect(manualUri(kManualPayerPage, base).path,
          '/super-loc/manual/locataire-echeances.html');
    });

    test('à la racine', () {
      final base = Uri.parse('http://localhost:44785/');
      expect(manualUri(kManualSignerPage, base).toString(),
          'http://localhost:44785/manual/locataire-signer-edl.html');
    });
  });

  group('openUserManual', () {
    final base = Uri.parse('http://localhost:44785/');

    test('délègue au launcher avec l\'URL résolue', () async {
      Uri? ouvert;
      final ok = await openUserManual(
        page: kManualSignerPage,
        base: base,
        launch: (u) async {
          ouvert = u;
          return true;
        },
      );
      expect(ok, isTrue);
      expect(ouvert.toString(),
          'http://localhost:44785/manual/locataire-signer-edl.html');
    });

    test('un launcher qui lève → false, jamais d\'exception', () async {
      final ok = await openUserManual(
          base: base, launch: (_) async => throw Exception('plugin absent'));
      expect(ok, isFalse);
    });
  });
}
