import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/immeuble_form_dirty.dart';

void main() {
  group('immeubleFormChanged', () {
    test('surface normalisée au chargement (60.00 → 60) : pas de changement', () {
      expect(
        immeubleFormChanged({'total_m2': '60.00'}, {'total_m2': '60'}),
        isFalse,
      );
      expect(
        immeubleFormChanged({'total_m2': '60.00'}, {'total_m2': '60,0'}),
        isFalse,
      );
    });

    test('null, vide et espaces sont équivalents', () {
      expect(
        immeubleFormChanged({'description': null}, {'description': '  '}),
        isFalse,
      );
      expect(
        immeubleFormChanged({'name': 'Villa'}, {'name': ' Villa '}),
        isFalse,
      );
    });

    test('une vraie modification est détectée', () {
      expect(immeubleFormChanged({'name': 'Villa'}, {'name': 'Villa 2'}), isTrue);
      expect(
        immeubleFormChanged({'total_m2': '60.00'}, {'total_m2': '61'}),
        isTrue,
      );
      expect(
        immeubleFormChanged({'location_meuble': true}, {'location_meuble': false}),
        isTrue,
      );
    });

    test('clé apparue ou disparue = différence si valeur non vide', () {
      expect(immeubleFormChanged({}, {'city': 'Caen'}), isTrue);
      expect(immeubleFormChanged({'city': 'Caen'}, {}), isTrue);
      expect(immeubleFormChanged({}, {'city': ''}), isFalse);
    });

    test('listes (photos) comparées élément par élément', () {
      expect(
        immeubleFormChanged({'p': ['a', 'b']}, {'p': ['a', 'b']}),
        isFalse,
      );
      expect(immeubleFormChanged({'p': ['a']}, {'p': ['a', 'b']}), isTrue);
      expect(immeubleFormChanged({'p': ['a', 'b']}, {'p': ['b', 'a']}), isTrue);
    });

    test("un texte libre n'est pas converti en nombre", () {
      expect(immeubleFormChanged({'name': '007'}, {'name': '7'}), isTrue);
    });
  });
}
