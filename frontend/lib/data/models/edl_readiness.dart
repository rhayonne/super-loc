/// Conditions **obligatoires** à renseigner avant de pouvoir signer/finaliser un
/// EDL (le bail et l'EDL sont signés ensemble). Sert à trois choses :
/// 1. le **badge** par onglet (nombre de champs obligatoires manquants) ;
/// 2. l'**indicateur** « obligatoire » sur chaque champ ;
/// 3. le **verrou** de finalisation (impossible tant que `missing` n'est pas vide).
///
/// Ne compte que des **champs de configuration** (fenêtre d'avenant, choix
/// garant, garants, mode de caution) — la signature elle-même est l'acte final,
/// pas un « champ à remplir avant de signer ».
library;

/// Une condition obligatoire manquante. Toutes vivent dans l'onglet « Bail »
/// (l'ancien onglet « Garant » y a été fusionné) — le badge de l'onglet est
/// simplement `missing.length`.
class EdlRequirement {
  final String label;

  /// Faux = simple avertissement : visible mais qui ne bloque pas la
  /// finalisation et ne compte pas dans le badge d'onglet.
  final bool bloquant;

  /// Explication affichée avec l'avertissement (facultative).
  final String? detail;

  const EdlRequirement(this.label, {this.bloquant = true, this.detail});
}

class EdlReadiness {
  const EdlReadiness._();

  /// Liste des conditions obligatoires **manquantes**. Vide = prêt à signer.
  static List<EdlRequirement> missing({
    required int? avenantWindowDays,
    required bool? bailAvecGarant,
    required int garantsCount,
    required String? cautionMode,
  }) {
    final out = <EdlRequirement>[];
    // Fenêtre d'avenant : rien n'est présélectionné → doit être choisie.
    if (avenantWindowDays == null) {
      out.add(const EdlRequirement("Fenêtre d'avenant"));
    }
    // Choix avec/sans garant, puis au moins un garant si « avec ».
    if (bailAvecGarant == null) {
      out.add(const EdlRequirement('Bail avec ou sans garant'));
    } else if (bailAvecGarant && garantsCount < 1) {
      out.add(const EdlRequirement('Au moins un garant'));
    }
    // Mode de règlement de la caution.
    if (cautionMode == null || cautionMode.isEmpty) {
      out.add(const EdlRequirement('Mode de règlement de la caution'));
    }
    return out;
  }

  /// Infobulle du bouton « Finaliser et signer » grisé : liste ce qu'il reste
  /// à compléter (« Complétez : Locataire, Fenêtre d'avenant »). Chaîne vide si
  /// rien ne manque. Le locataire figure en tête : sans lui, rien d'autre n'a
  /// de sens.
  static String completezMessage({
    required bool hasLocataire,
    required Iterable<String> manquants,
  }) {
    final items = [if (!hasLocataire) 'Locataire', ...manquants];
    return items.isEmpty ? '' : 'Complétez : ${items.join(', ')}';
  }

  /// Points **non bloquants** mais à signaler (ticket W2-5). Volontairement
  /// séparés de [missing] : celui-ci alimente le badge de l'onglet « Bail » et
  /// le verrou de finalisation — y ajouter le DPE changerait ces deux
  /// comportements. Ici, aucun effet sur eux ; l'appelant choisit où afficher.
  ///
  /// - [dpeClasse] : classe DPE de l'immeuble (`Immeubles.dpe_classe`) ; vide
  ///   ou null → avertissement « DPE de l'immeuble renseigné ».
  static List<EdlRequirement> avertissements({required String? dpeClasse}) {
    final dpe = dpeClasse?.trim();
    return [
      if (dpe == null || dpe.isEmpty)
        const EdlRequirement(
          "DPE de l'immeuble renseigné",
          bloquant: false,
          detail: "La classe DPE n'est pas renseignée dans la fiche de "
              "l'immeuble : elle figure au bail (article 2) et dans la liste "
              'des annexes (article 9.1). Le DPE reste à remettre au locataire.',
        ),
    ];
  }
}

/// Modes de règlement de la caution (dépôt de garantie).
enum CautionMode {
  cheque('cheque', 'Chèque'),
  virement('virement', 'Virement (SEPA)'),
  especes('especes', 'Espèces'),
  weroPaypal('wero_paypal', 'Wero / PayPal');

  const CautionMode(this.raw, this.label);
  final String raw;
  final String label;

  static CautionMode? fromRaw(String? raw) {
    for (final m in CautionMode.values) {
      if (m.raw == raw) return m;
    }
    return null;
  }
}
