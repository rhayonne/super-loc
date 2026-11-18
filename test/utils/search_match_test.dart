import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/search_match.dart';

void main() {
  test('foldForSearch : casse et accents retirés', () {
    expect(foldForSearch('Décembre'), 'decembre');
    expect(foldForSearch('Élodie Ça'), 'elodie ca');
    expect(foldForSearch('CŒUR'), 'coeur');
  });

  group('matchesSearchTokens', () {
    const fields = ['Lucas Martin', 'Loyer — décembre 2026', 'Colocation · Jardin'];

    test('chaque mot peut venir d\'un champ différent (F5)', () {
      expect(matchesSearchTokens('Lucas décembre 2026', fields), isTrue);
    });

    test('ordre libre, sans accent ni casse', () {
      expect(matchesSearchTokens('2026 DECEMBRE lucas', fields), isTrue);
    });

    test('un mot absent suffit à exclure', () {
      expect(matchesSearchTokens('Lucas janvier', fields), isFalse);
    });

    test('requête vide ou espaces : tout passe', () {
      expect(matchesSearchTokens('', fields), isTrue);
      expect(matchesSearchTokens('   ', fields), isTrue);
    });

    test('champs null ignorés ; tiret cadratin = mot comme un autre', () {
      expect(matchesSearchTokens('loyer — decembre', [null, ...fields]), isTrue);
      expect(matchesSearchTokens('x', const [null]), isFalse);
    });
  });
}
