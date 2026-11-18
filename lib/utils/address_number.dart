/// Rend le **numéro de voie** que la personne a tapé quand la suggestion de la
/// BAN n'en porte pas.
///
/// Constat E2E : on tape « 24 rue Saint-Pierre Caen », la BAN propose
/// « Rue Saint-Pierre 14000 Caen » (rue sans numéro connu) et, en choisissant
/// la suggestion, le champ perd le « 24 ». Sur un bail, un domicile sans numéro
/// ne localise personne.
///
/// Règles :
/// - si [label] commence déjà par un chiffre, la BAN connaissait le numéro :
///   on garde son libellé tel quel ;
/// - sinon, si [typed] commence par un numéro de voie (1 à 4 chiffres, avec un
///   suffixe `bis`/`ter`/`quater` ou une lettre a-d éventuels) suivi du reste
///   de l'adresse, on le replace devant [label] ;
/// - sinon, [label] inchangé. Un code postal (5 chiffres) n'est jamais pris
///   pour un numéro.
String keepTypedHouseNumber(String typed, String label) {
  if (RegExp(r'^\s*\d').hasMatch(label)) return label;
  final m = _typedNumberRe.firstMatch(typed);
  if (m == null) return label;
  return '${m.group(1)} $label';
}

final _typedNumberRe = RegExp(
  r'^\s*(\d{1,4}(?:\s?(?:bis|ter|quater)|[a-d])?)(?=[\s,]+\S)',
  caseSensitive: false,
);

/// Numéro de voie en tête de [text] (« 24 », « 12 bis », « 7b »), normalisé
/// (minuscules, sans espace) pour pouvoir être **comparé**, ou `null`.
///
/// Même grammaire que [keepTypedHouseNumber] : un code postal (5 chiffres)
/// n'est jamais pris pour un numéro, et un numéro seul (rien derrière) non plus.
String? typedHouseNumber(String text) {
  final m = _typedNumberRe.firstMatch(text);
  if (m == null) return null;
  return m.group(1)!.toLowerCase().replaceAll(RegExp(r'\s'), '');
}

/// `true` si les deux adresses ne portent pas le même numéro de voie
/// (« 24 rue X » vs « rue X », ou « 24 » vs « 26 »).
bool houseNumberChanged(String before, String after) =>
    typedHouseNumber(before) != typedHouseNumber(after);

/// Les coordonnées gardées en mémoire sont-elles **périmées** par rapport à
/// l'adresse affichée ?
///
/// [geocodedAddress] est le texte pour lequel on a obtenu les coordonnées
/// (libellé BAN de la suggestion choisie, ou adresse enregistrée). Si le
/// numéro de voie a été ajouté/modifié à la main depuis — ou si le texte a
/// changé — le point est au mieux au niveau de la rue : il faut re-géocoder.
/// `null` = aucune coordonnée mémorisée → rien à comparer (c'est le cas
/// « coordonnées manquantes », géré ailleurs).
bool addressCoordinatesStale({
  required String? geocodedAddress,
  required String currentAddress,
}) {
  if (geocodedAddress == null) return false;
  String norm(String v) => v.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (norm(geocodedAddress) == norm(currentAddress)) return false;
  return true; // texte différent : numéro modifié, ou adresse autre
}
