import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/date_time_utils.dart';

void main() {
  group('nowUtcIso', () {
    test('se termine par Z (UTC explicite)', () {
      expect(nowUtcIso().endsWith('Z'), isTrue);
    });

    test('est un instant proche de maintenant, quel que soit le fuseau', () {
      final parsed = DateTime.parse(nowUtcIso());
      expect(parsed.isUtc, isTrue);
      expect(parsed.difference(DateTime.now()).abs().inSeconds, lessThan(5));
    });
  });

  group('toUtcIso', () {
    test('une heure locale est convertie en UTC avec suffixe Z', () {
      final local = DateTime(2026, 11, 15, 19, 39);
      final iso = toUtcIso(local);
      expect(iso.endsWith('Z'), isTrue);
      expect(DateTime.parse(iso).isAtSameMomentAs(local), isTrue);
    });
  });

  group('parseTimestamptz', () {
    test('donne l\'heure locale du même instant', () {
      final p = parseTimestamptz('2026-11-15T18:39:00+00:00');
      expect(p.isUtc, isFalse);
      expect(
        p.isAtSameMomentAs(DateTime.utc(2026, 11, 15, 18, 39)),
        isTrue,
      );
      // Heure locale = UTC + offset du fuseau de la machine.
      expect(p.hour, DateTime.utc(2026, 11, 15, 18, 39).toLocal().hour);
    });

    test('respecte un offset non nul (+01:00 → 17:39Z)', () {
      final p = parseTimestamptz('2026-11-15T18:39:00+01:00');
      expect(p.toUtc(), DateTime.utc(2026, 11, 15, 17, 39));
    });

    test('aller-retour écriture → lecture sans décalage', () {
      final saisi = DateTime(2026, 11, 15, 19, 39, 12);
      final relu = parseTimestamptz(toUtcIso(saisi));
      expect(relu, saisi);
      expect(relu.hour, 19);
      expect(relu.minute, 39);
    });

    test('aller-retour nowUtcIso → parseTimestamptz', () {
      final avant = DateTime.now();
      final relu = parseTimestamptz(nowUtcIso());
      expect(relu.difference(avant).abs().inSeconds, lessThan(5));
    });
  });

  group('parseTimestamptzOrNull', () {
    test('null, vide et illisible → null', () {
      expect(parseTimestamptzOrNull(null), isNull);
      expect(parseTimestamptzOrNull(''), isNull);
      expect(parseTimestamptzOrNull('pas une date'), isNull);
      expect(parseTimestamptzOrNull(42), isNull);
    });

    test('valide → heure locale', () {
      final p = parseTimestamptzOrNull('2026-11-15T18:39:00Z');
      expect(p, isNotNull);
      expect(p!.isUtc, isFalse);
    });
  });
}
