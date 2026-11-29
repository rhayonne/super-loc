const _accentFrom = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
const _accentTo = 'aaaaaaceeeeiiiinooooouuuuyyoa';

/// Minuscules, sans accents ni ponctuation, en mots séparés par un espace
/// (`« Saint-Pierre, Évreux »` → `['saint','pierre','evreux']`).
///
/// Base commune de la comparaison d'adresses : `joinAddress` (bail) et la
/// recherche BAN (`AddressSearchService`, rue tapée ≈ rue proposée).
List<String> addressTokens(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final ch = String.fromCharCode(r);
    final i = _accentFrom.indexOf(ch);
    b.write(i >= 0 ? _accentTo[i] : ch);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[̀-ͯ]'), '') // accents décomposés (NFD)
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(' ')
      .where((t) => t.isNotEmpty)
      .toList();
}
