/// Recherche dans le catalogue des meubles (`Meubles_Reference`) — Dart pur.
///
/// Deux défauts de la recherche « contient » d'origine (constat P-11) :
///  * elle était sensible aux accents : « refri » ne trouvait pas
///    « Réfrigérateur » ;
///  * elle ignorait le vocabulaire courant : on tape « frigo », le catalogue dit
///    « Réfrigérateur ».
///
/// Le catalogue n'a pas de colonne d'alias : les synonymes vivent ici, à un
/// seul endroit, pour le formulaire d'article ET le pop-up d'électroménager.
library;

import 'package:habitafrance/data/models/inventaire.dart';

/// Minuscules, sans accents ni espaces de bord — pour comparer deux saisies.
String normalizeMeubleText(String input) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final lower = input.toLowerCase().trim();
  final sb = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final i = from.indexOf(ch);
    sb.write(i >= 0 ? to[i] : ch);
  }
  return sb.toString();
}

/// Mots courants → nom du catalogue (les deux côtés déjà normalisés).
/// Clé = nom du catalogue ; valeurs = ce que les gens tapent réellement.
const Map<String, List<String>> kMeubleSynonymes = {
  'refrigerateur': ['frigo', 'frigidaire', 'refrigerateur', 'frigerateur'],
  'frigidaire': ['frigo', 'refrigerateur'],
  'congelateur': ['freezer', 'congelo', 'congel'],
  'lave-linge': ['machine a laver', 'lave linge', 'lavelinge'],
  'seche-linge': ['seche linge', 'sechoir'],
  'lave-vaisselle': ['lave vaisselle'],
  'micro-ondes': ['micro onde', 'microonde', 'micro-onde'],
  'plaques de cuisson': [
    'table de cuisson',
    'plaque',
    'cuisiniere',
    'gaziniere',
    'induction',
    'vitroceramique',
  ],
  'hotte': ['aspirante', 'extracteur'],
  'television': ['tv', 'tele'],
  'canape': ['sofa'],
};

/// Vrai si [ref] correspond à la saisie [query] : par son nom, sa catégorie,
/// ou un synonyme courant — sans tenir compte des accents ni de la casse.
/// Une saisie vide correspond à tout.
bool meubleMatchesQuery(MeubleReferenceModel ref, String query) {
  final q = normalizeMeubleText(query);
  if (q.isEmpty) return true;
  final nom = normalizeMeubleText(ref.nom);
  if (nom.contains(q)) return true;
  final cat = ref.categorie;
  if (cat != null && normalizeMeubleText(cat).contains(q)) return true;
  final synonymes = kMeubleSynonymes[nom];
  if (synonymes == null) return false;
  // « fri » doit proposer le réfrigérateur (début de « frigo ») ; l'inverse
  // (« frigo américain » contient « frigo ») aussi.
  return synonymes.any((s) => s.contains(q) || q.contains(s));
}

/// Les références du catalogue correspondant à [query], nom exact d'abord,
/// puis celles dont le nom commence par la saisie, puis le reste.
List<MeubleReferenceModel> filterMeubleRefs(
  Iterable<MeubleReferenceModel> refs,
  String query, {
  int? limit,
}) {
  final q = normalizeMeubleText(query);
  final found = refs.where((r) => meubleMatchesQuery(r, query)).toList();
  if (q.isNotEmpty) {
    int rank(MeubleReferenceModel r) {
      final n = normalizeMeubleText(r.nom);
      if (n == q) return 0;
      if (n.startsWith(q)) return 1;
      if (n.contains(q)) return 2;
      return 3;
    }

    // Tri stable : à rang égal, l'ordre du catalogue est conservé.
    final indexed = found.asMap().entries.toList()
      ..sort((a, b) {
        final c = rank(a.value).compareTo(rank(b.value));
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    found
      ..clear()
      ..addAll(indexed.map((e) => e.value));
  }
  return limit == null ? found : found.take(limit).toList();
}

/// La référence dont le nom est exactement [text] (accents/casse ignorés),
/// sinon null → l'article sera enregistré en nom libre.
MeubleReferenceModel? exactMeubleRef(
  Iterable<MeubleReferenceModel> refs,
  String text,
) {
  final q = normalizeMeubleText(text);
  if (q.isEmpty) return null;
  for (final r in refs) {
    if (normalizeMeubleText(r.nom) == q) return r;
  }
  return null;
}
