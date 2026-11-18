/// Nom **affiché** d'une section d'état des lieux (pur Dart, testable).
///
/// En base, la section de la chambre s'appelle « CHAMBRE — NOM » et celles
/// des pièces sont en capitales (clé de rapprochement : voir `_sectionFor`).
/// À l'écran cela donnait « CHAMBRE — CHAMBRE TEST A » : le mot « chambre »
/// deux fois, le tout crié. On n'affiche que **le nom**, en casse normale
/// (« Chambre Test A ») ; la valeur stockée ne change pas.
String edlSectionDisplayName(String nom) {
  var t = nom.trim();
  const prefix = 'CHAMBRE — ';
  if (t.toUpperCase().startsWith(prefix) && t.length > prefix.length) {
    t = t.substring(prefix.length).trim();
  }
  // Seulement si tout est en capitales : un nom saisi à la main
  // (« Salle d'eau Nord ») garde sa casse.
  if (t != t.toUpperCase() || t == t.toLowerCase()) return t;
  final out = StringBuffer();
  var debutMot = true;
  for (final ch in t.runes.map(String.fromCharCode)) {
    out.write(debutMot ? ch : ch.toLowerCase());
    debutMot = ch == ' ' || ch == '-' || ch == "'" || ch == '’';
  }
  return out.toString();
}
