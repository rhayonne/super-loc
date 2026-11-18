/// Recherche texte **tolérante** (pur Dart) : sans casse, sans accents, et par
/// **mots** — « Lucas décembre 2026 » retrouve « Loyer — décembre 2026 » du
/// locataire « Lucas Martin » : chaque mot doit figurer quelque part dans la
/// ligne, dans n'importe quel ordre. Avant, la saisie entière devait être une
/// sous-chaîne continue d'UN seul champ, ce qui rendait vide toute recherche
/// croisant deux colonnes (nom + mois).
library;

const _accents = {
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'á': 'a',
  'ã': 'a',
  'å': 'a',
  'ç': 'c',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'í': 'i',
  'ì': 'i',
  'ñ': 'n',
  'ô': 'o',
  'ö': 'o',
  'ó': 'o',
  'ò': 'o',
  'õ': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ú': 'u',
  'ÿ': 'y',
  'œ': 'oe',
  'æ': 'ae',
};

/// Minuscules + accents retirés (« Décembre » → « decembre »).
String foldForSearch(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.runes.map(String.fromCharCode)) {
    b.write(_accents[ch] ?? ch);
  }
  return b.toString();
}

/// Vrai si **chaque mot** de [query] figure dans l'un des [fields].
/// Requête vide → vrai (pas de filtre). Les mots sont séparés par des espaces ;
/// un tiret cadratin isolé (« — ») est un mot comme un autre.
bool matchesSearchTokens(String query, Iterable<String?> fields) {
  final tokens = foldForSearch(query)
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return true;
  final hay = foldForSearch(fields.whereType<String>().join(' '));
  return tokens.every(hay.contains);
}
