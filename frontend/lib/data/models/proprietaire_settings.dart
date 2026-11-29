/// Réglages du propriétaire (table `Proprietaire_Settings`, 1 ligne par
/// propriétaire — ticket W4-4). Dart pur, testable sans base.
///
/// **Ligne absente = valeurs par défaut** : un propriétaire qui n'a jamais
/// ouvert le réglage a les relances automatiques **activées**. Même règle côté
/// serveur (`coalesce(relances_auto, true)` dans `process_echeances_relances`).
class ProprietaireSettings {
  /// Relances et passage « en retard » automatiques des échéances.
  final bool relancesAuto;

  const ProprietaireSettings({this.relancesAuto = true});

  /// Réglages d'un propriétaire qui n'a encore rien choisi.
  static const defaults = ProprietaireSettings();

  /// Tolérant : ligne `null`, clé absente ou valeur non booléenne → défaut
  /// (activé). Seul un `false` explicite coupe les relances.
  factory ProprietaireSettings.fromMap(Map<String, dynamic>? map) {
    final v = map?['relances_auto'];
    return ProprietaireSettings(relancesAuto: v is bool ? v : true);
  }

  ProprietaireSettings copyWith({bool? relancesAuto}) =>
      ProprietaireSettings(relancesAuto: relancesAuto ?? this.relancesAuto);

  /// Ligne à écrire pour [ownerId] (upsert sur `owner_id`).
  Map<String, dynamic> toUpsert(String ownerId) => {
        'owner_id': ownerId,
        'relances_auto': relancesAuto,
      };
}
