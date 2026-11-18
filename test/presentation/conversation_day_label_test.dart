import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/conversation_view.dart';

void main() {
  final now = DateTime(2026, 11, 18, 9, 30);

  group('messageDayLabel', () {
    test('même jour (même à 00:01) → Aujourd\'hui', () {
      expect(messageDayLabel(DateTime(2026, 11, 18, 0, 1), now: now),
          "Aujourd'hui");
      expect(messageDayLabel(DateTime(2026, 11, 18, 23, 59), now: now),
          "Aujourd'hui");
    });
    test('la veille → Hier, même à 23:59', () {
      expect(messageDayLabel(DateTime(2026, 11, 17, 23, 59), now: now), 'Hier');
    });
    test('veille à cheval sur un début de mois', () {
      expect(
        messageDayLabel(DateTime(2026, 10, 31, 12),
            now: DateTime(2026, 11, 1, 8)),
        'Hier',
      );
    });
    test('plus ancien → dd/MM/yyyy', () {
      expect(messageDayLabel(DateTime(2026, 11, 16, 12), now: now),
          '16/11/2026');
      expect(messageDayLabel(DateTime(2025, 1, 5), now: now), '05/01/2025');
    });
  });

  group('isSameMessageDay', () {
    test('même date locale', () {
      expect(isSameMessageDay(DateTime(2026, 11, 18, 1), DateTime(2026, 11, 18, 23)),
          isTrue);
      expect(isSameMessageDay(DateTime(2026, 11, 18, 23, 59),
          DateTime(2026, 11, 19, 0, 1)), isFalse);
    });
  });
}
