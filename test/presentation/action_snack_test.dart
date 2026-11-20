import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/widgets/action_snack.dart';
import 'package:habitafrance/presentation/widgets/contact_dialog.dart';

void main() {
  group('snackDuration', () {
    test('avec action : au moins 10 s', () {
      expect(snackDuration(hasAction: true), const Duration(seconds: 10));
      expect(snackDuration(hasAction: true, base: const Duration(seconds: 4)),
          const Duration(seconds: 10));
      expect(snackDuration(hasAction: true, base: const Duration(seconds: 6)),
          const Duration(seconds: 10));
    });
    test('avec action et durée de base plus longue : on garde la plus longue', () {
      expect(snackDuration(hasAction: true, base: const Duration(seconds: 15)),
          const Duration(seconds: 15));
    });
    test('sans action : reste court', () {
      expect(snackDuration(hasAction: false), kInfoSnackDuration);
      expect(snackDuration(hasAction: false, base: const Duration(seconds: 6)),
          const Duration(seconds: 6));
    });
  });

  test('snackbar de candidature : ≥ 10 s avec action, court sans', () {
    expect(contactSentSnackBar('x', onOpen: () {}).duration,
        const Duration(seconds: 10));
    expect(contactSentSnackBar('x').duration, const Duration(seconds: 6));
  });
}
