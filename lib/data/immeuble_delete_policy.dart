import 'package:habitafrance/data/models/etat_de_lieux.dart';

/// Règle de **suppression d'un immeuble** — Dart pur, testable sans base.
///
/// Un immeuble peut être supprimé tant qu'il n'a **aucun historique** : pas
/// d'état des lieux (donc pas de bail), pas de recette ni de facture, pas de
/// demande de contact, aucune chambre louée. Dans ce cas seul le contenu
/// « de structure » part avec lui (inventaire, pièces, chambres vides) ; les
/// lots de copropriété appartiennent au catalogue du propriétaire : ils sont
/// **détachés**, pas supprimés.
///
/// Sinon on **bloque** avec une phrase qui dit pourquoi et quoi faire — la
/// base garde la trace (contrats, comptabilité) et « Désactiver » reste la
/// voie pour retirer l'immeuble de l'annonce.
class ImmeubleDeleteCounts {
  /// États des lieux **visibles** (entrée, sortie, actifs ou non) — un EDL = un
  /// bail. N'inclut **pas** le collectif interne d'un bail individuel (voir
  /// [edlInternes] et [countEdlRows]) : l'utilisateur ne le voit nulle part.
  final int edl;

  /// Collectifs internes de bail individuel (`partie=commune` +
  /// `type_bail=individuel`, cf. `EtatDesLieuxModel.isCollectifInterne`).
  /// Ils bloquent aussi la suppression (la base les garde) mais ne sont jamais
  /// comptés dans le message : « 4 états des lieux » alors que la liste n'en
  /// montre que 3 était incompréhensible.
  final int edlInternes;
  final int recettes;
  final int factures;
  final int demandes;

  /// Décomptes de vétusté (`vetuste_decompte`) : la FK vers l'immeuble est en
  /// CASCADE — sans ce blocage, un décompte manuel partirait en silence.
  final int decomptes;

  /// Chambres marquées « louées » (`est_loue`).
  final int chambresLouees;

  // Contenu qui partirait avec l'immeuble (sert au message de confirmation).
  final int chambres;
  final int pieces;
  final int inventaire;
  final int lots;

  const ImmeubleDeleteCounts({
    this.edl = 0,
    this.edlInternes = 0,
    this.recettes = 0,
    this.factures = 0,
    this.demandes = 0,
    this.decomptes = 0,
    this.chambresLouees = 0,
    this.chambres = 0,
    this.pieces = 0,
    this.inventaire = 0,
    this.lots = 0,
  });
}

/// Verdict : [allowed] ou la liste des [reasons] (une phrase par blocage).
class ImmeubleDeleteVerdict {
  final bool allowed;
  final List<String> reasons;
  const ImmeubleDeleteVerdict(this.allowed, this.reasons);

  /// Message unique pour un snackbar / dialogue de refus.
  String get message => allowed
      ? ''
      : 'Impossible de supprimer cet immeuble : ${reasons.join(' ; ')}. '
          'Vous pouvez le désactiver pour le retirer des annonces.';
}

/// Phrase accordée : au singulier [un] est une phrase complète (« une chambre
/// est louée »), au pluriel on la précède du nombre.
String _plural(int n, String un, String plusieurs) =>
    n > 1 ? '$n $plusieurs' : un;

/// Nom compté : « 1 chambre » / « 3 chambres ».
String _count(int n, String un, String plusieurs) =>
    n > 1 ? '$n $plusieurs' : '$n $un';

/// Applique la règle de suppression aux [c]ompteurs de l'immeuble.
ImmeubleDeleteVerdict evaluateImmeubleDelete(ImmeubleDeleteCounts c) {
  final reasons = <String>[
    if (c.edl > 0)
      _plural(c.edl, 'un état des lieux ou bail y est lié',
          'états des lieux / baux y sont liés')
    else if (c.edlInternes > 0)
      // Reste uniquement le collectif interne (invisible) d'un contrat.
      'un contrat (parties communes) y est encore lié',
    if (c.chambresLouees > 0)
      _plural(c.chambresLouees, 'une chambre est louée',
          'chambres sont louées'),
    if (c.recettes > 0)
      _plural(c.recettes, 'une recette (échéance) y est rattachée',
          'recettes (échéances) y sont rattachées'),
    if (c.factures > 0)
      _plural(c.factures, 'une facture y est rattachée',
          'factures y sont rattachées'),
    if (c.demandes > 0)
      _plural(c.demandes, 'une demande de contact existe',
          'demandes de contact existent'),
    if (c.decomptes > 0)
      _plural(c.decomptes, 'un décompte de vétusté y est rattaché',
          'décomptes de vétusté y sont rattachés'),
  ];
  return ImmeubleDeleteVerdict(reasons.isEmpty, reasons);
}

/// Texte du dialogue de confirmation : **ce qui sera supprimé**.
String immeubleDeleteConfirmMessage(String nom, ImmeubleDeleteCounts c) {
  final items = <String>[
    if (c.chambres > 0) _count(c.chambres, 'chambre', 'chambres'),
    if (c.pieces > 0) _count(c.pieces, 'pièce', 'pièces'),
    if (c.inventaire > 0)
      _count(c.inventaire, "article d'inventaire", "articles d'inventaire"),
  ];
  final contenu = items.isEmpty
      ? ''
      : ' Seront aussi supprimés : ${items.join(', ')}.';
  final lots = c.lots == 0
      ? ''
      : c.lots == 1
          ? ' Son lot de copropriété reste dans votre catalogue '
              '(il sera simplement détaché).'
          : ' Ses ${c.lots} lots de copropriété restent dans votre catalogue '
              '(ils seront simplement détachés).';
  return "L'immeuble « $nom » sera supprimé définitivement.$contenu$lots "
      'Cette action est irréversible.';
}

/// Sépare les lignes `etat_de_lieux` (`partie`, `type_bail`) de l'immeuble en
/// **EDL visibles** et **collectifs internes**. Même prédicat que
/// `EtatDesLieuxModel.isCollectifInterne` (partie commune d'un bail
/// individuel), appliqué aux valeurs brutes de la base — [PartieEdl.raw] évite
/// de réécrire la chaîne `commune` à la main.
({int visibles, int internes}) countEdlRows(
  Iterable<Map<String, dynamic>> rows,
) {
  var internes = 0;
  var visibles = 0;
  for (final r in rows) {
    final interne = r['partie'] == PartieEdl.commune.raw &&
        r['type_bail'] == 'individuel';
    interne ? internes++ : visibles++;
  }
  return (visibles: visibles, internes: internes);
}
