/// Détection de **modifications réelles** du formulaire d'immeuble — Dart pur.
///
/// `FormBuilder.isDirty` passe à vrai dès qu'un champ reçoit un `didChange`,
/// même avec la même valeur : en édition, le chargement du type, de l'adresse
/// ou de la surface (`60.00` → `60`) suffisait à faire apparaître
/// « Modifications non sauvegardées » sans que l'utilisateur ait rien touché.
/// On compare donc les valeurs **normalisées** à un instantané pris une fois le
/// formulaire chargé : seule une vraie différence compte.
library;

/// Champs numériques saisis en texte : « 60.00 », « 60 » et « 60,0 » sont la
/// même valeur.
const Set<String> kImmeubleNumericKeys = {
  'total_m2',
  'prix_loyer',
  'depot_garantie_mois',
  'duree_bail_mois',
};

/// Valeur comparable : texte rogné (vide → `null`), nombre normalisé pour les
/// clés de [numericKeys], listes normalisées élément par élément.
Object? normalizeImmeubleFormValue(
  String key,
  Object? value, {
  Set<String> numericKeys = kImmeubleNumericKeys,
}) {
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return null;
    if (numericKeys.contains(key)) {
      final n = double.tryParse(t.replaceAll(',', '.'));
      if (n != null) return double.parse(n.toStringAsFixed(4));
    }
    return t;
  }
  if (value is List) {
    return [for (final v in value) normalizeImmeubleFormValue(key, v)];
  }
  return value;
}

bool _same(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Vrai si [current] diffère réellement de [baseline] (clés absentes = `null`).
bool immeubleFormChanged(
  Map<String, Object?> baseline,
  Map<String, Object?> current, {
  Set<String> numericKeys = kImmeubleNumericKeys,
}) {
  final keys = {...baseline.keys, ...current.keys};
  for (final k in keys) {
    final a = normalizeImmeubleFormValue(k, baseline[k], numericKeys: numericKeys);
    final b = normalizeImmeubleFormValue(k, current[k], numericKeys: numericKeys);
    if (!_same(a, b)) return true;
  }
  return false;
}
