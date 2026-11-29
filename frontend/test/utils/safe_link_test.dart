import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/safe_link.dart';

void main() {
  group('safeExternalUri', () {
    test('accepte http(s) avec hôte et mailto', () {
      expect(safeExternalUri('https://habitafrance.fr/x'), isNotNull);
      expect(safeExternalUri('http://example.com'), isNotNull);
      expect(safeExternalUri('mailto:support@example.com'), isNotNull);
      expect(safeExternalUri('  HTTPS://Example.com  '), isNotNull);
    });

    test('refuse les schémas dangereux ou inattendus', () {
      for (final href in [
        'javascript:alert(1)',
        'JavaScript:alert(document.cookie)',
        'data:text/html,<script>alert(1)</script>',
        'file:///etc/passwd',
        'intent://scan/#Intent;scheme=zxing;end',
        'vbscript:msgbox(1)',
        'tel:+33600000000',
      ]) {
        expect(safeExternalUri(href), isNull, reason: href);
      }
    });

    test('refuse les liens vides, relatifs ou sans hôte', () {
      expect(safeExternalUri(null), isNull);
      expect(safeExternalUri(''), isNull);
      expect(safeExternalUri('/relatif'), isNull);
      expect(safeExternalUri('https://'), isNull);
      expect(safeExternalUri('mailto:'), isNull);
    });
  });
}
