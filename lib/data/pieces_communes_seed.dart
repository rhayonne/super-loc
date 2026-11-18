/// Modèle fixe des parties communes (pièces) générées automatiquement au
/// cadastro d'un immeuble, avec leur inventaire par pièce.
///
/// Source : documents EDL réels (Maquettes/). Les équipements de **mur**
/// (MUR A/B/C/D et la ligne « MURS ») sont volontairement exclus.
/// L'inventaire n'est créé que si la location est **meublée**.
library;

/// Une pièce commune du modèle : son nom + la liste des équipements (inventaire).
class PieceCommuneSeed {
  final String nom;
  final List<String> equipements;
  const PieceCommuneSeed(this.nom, this.equipements);

  /// Inventaire **allégé** (« jeu minimal ») : la liste complète moins le
  /// détail de la vaisselle, des ustensiles et des petits accessoires
  /// ([kEquipementsHorsJeuMinimal]). Reste le bâti (sol, plafond, fenêtre…),
  /// les équipements fixes et le gros mobilier / électroménager.
  List<String> get equipementsMinimaux => [
    for (final e in equipements)
      if (!kEquipementsHorsJeuMinimal.contains(e)) e,
  ];

  /// La liste à créer selon l'option choisie par le propriétaire.
  List<String> equipementsPour({required bool minimal}) =>
      minimal ? equipementsMinimaux : equipements;
}

/// Pièces communes **cochées par défaut** à la création d'un immeuble (W4-10) :
/// ce que tout logement possède. Les trois autres (Entrée et Placard, Arrière
/// cuisine, Balcon) dépendent du bien et restent à cocher. Tout est décochable.
const List<String> kPiecesCommunesParDefaut = [
  'Séjour',
  'Cuisine',
  'Salle de bain',
  'WC',
];

/// Articles **retirés** par l'option « inventaire allégé » : vaisselle,
/// ustensiles, accessoires et petit matériel d'entretien — ce qui faisait
/// passer une génération à plus de 100 lignes à renseigner une par une dans
/// l'état des lieux (constat P-12). Ils restent ajoutables à la main.
const Set<String> kEquipementsHorsJeuMinimal = {
  // Séjour
  'Coussins',
  'Multiprise',
  'Boîtier TV Orange',
  'Guide TV Orange',
  'Box TV',
  'Tringle',
  'Tapis',
  // Cuisine — accessoires des appareils
  'Grille four',
  'Lèche-frite',
  'Grille micro-onde',
  'Cloche micro-onde',
  // Cuisine — vaisselle et ustensiles
  'Bols',
  'Verre à eau',
  'Tasse à café',
  'Grandes assiettes',
  'Assiettes soupe',
  'Assiettes dessert',
  'Couteaux',
  'Fourchettes',
  'Cuillère à soupe',
  'Cuillère à dessert',
  'Dessous de plat',
  'Louche',
  'Spatule',
  'Cuillère de service',
  'Couteaux de cuisine',
  'Pichet à eau',
  'Fouet de cuisine',
  'Passoire',
  'Saladier',
  'Poêle',
  'Casserole',
  'Wok',
  'Couvercle silicone',
  'Égouttoir',
  'Grand plat four',
  'Petit plat four',
  'Plat inox',
  'Cocotte grise',
  'Couvercle cocotte',
  'Casserole inox manche bois',
  'Poêle grise',
  'Ouvre-boîte',
  'Décapsuleur',
  "Couteau d'office",
  'Fourchette à viande',
  'Ciseaux',
  // Arrière cuisine — petit matériel d'entretien
  'Balai',
  'Toile',
  'Pelle',
  'Seau',
  'Balayette',
  'Presse serpillière',
  // Salle de bain / WC — accessoires
  'Patère',
  'Brosse WC',
  'Dérouleur papier',
};

/// Les 7 pièces communes standard, dans l'ordre de création.
const List<PieceCommuneSeed> kPiecesCommunesSeed = [
  PieceCommuneSeed('Séjour', [
    'Porte',
    'Sol',
    'Plinthes',
    'Plafond',
    'Fenêtre',
    'Chauffage',
    'Interrupteurs',
    'Prise RJ45',
    'Prises courant',
    'Éclairage',
    'Table à manger + rallonge',
    'Chaises',
    'Meuble TV',
    'Box TV',
    'TV',
    'Tables basses',
    'Canapé',
    'Tapis',
    'Tringle',
    'Rideaux',
    'Coussins',
    'Lampe sur pied',
    'Multiprise',
    'Boîtier TV Orange',
    'Guide TV Orange',
    'Meuble de rangement',
  ]),
  PieceCommuneSeed('Entrée et Placard', [
    'Porte palière',
    'Sol',
    'Plinthes',
    'Plafond',
    'Interrupteurs',
    'Prises',
    'Éclairage',
    'Portes placard',
    'Prise RJ45',
    'Prise électrique',
    'Box internet',
    'Boîtier fibre',
    'Interphone',
    'Fer à repasser',
    'Multiprise',
  ]),
  PieceCommuneSeed('Cuisine', [
    'Sol',
    'Plinthes',
    'Plafond',
    "Ballon d'eau chaude",
    'Plan de travail',
    'Évier',
    'Meuble sous évier',
    'Grille de ventilation',
    'Fenêtre',
    'Volets / stores',
    'Placard sous plan de travail',
    'Chauffage',
    'Ventilation',
    'Interrupteurs',
    'Prises',
    'Éclairage',
    'Plaques de cuisson',
    'Four',
    'Grille four',
    'Lèche-frite',
    'Micro-ondes',
    'Grille micro-onde',
    'Cloche micro-onde',
    'Hotte',
    'Poubelle',
    'Bols',
    'Verre à eau',
    'Tasse à café',
    'Grandes assiettes',
    'Assiettes soupe',
    'Assiettes dessert',
    'Couteaux',
    'Fourchettes',
    'Cuillère à soupe',
    'Cuillère à dessert',
    'Dessous de plat',
    'Louche',
    'Spatule',
    'Cuillère de service',
    'Couteaux de cuisine',
    'Pichet à eau',
    'Fouet de cuisine',
    'Passoire',
    'Saladier',
    'Poêle',
    'Casserole',
    'Wok',
    'Couvercle silicone',
    'Égouttoir',
    'Grand plat four',
    'Petit plat four',
    'Plat inox',
    'Cocotte grise',
    'Couvercle cocotte',
    'Casserole inox manche bois',
    'Poêle grise',
    'Ouvre-boîte',
    'Décapsuleur',
    "Couteau d'office",
    'Fourchette à viande',
    'Ciseaux',
  ]),
  PieceCommuneSeed('Arrière cuisine', [
    'Porte',
    'Sol',
    'Plinthes',
    'Plafond',
    'Fenêtre',
    'Interrupteurs',
    'Prises',
    'Éclairage',
    'Réfrigérateur',
    'Aspirateur',
    'Balai',
    'Toile',
    'Pelle',
    'Table de repassage',
    'Seau',
    'Balayette',
    'Presse serpillière',
    'Escabeau',
  ]),
  PieceCommuneSeed('Balcon', [
    'Balustrade',
    'Surface sol',
  ]),
  PieceCommuneSeed('Salle de bain', [
    'Porte',
    'Sol',
    'Plinthes',
    'Faïence',
    'Plafond',
    'Fenêtre',
    'Tiroirs',
    'Lavabo',
    'Douche',
    'Plomberie',
    'Chauffage',
    'Grille de ventilation',
    'Prises',
    'Éclairage',
    'Patère',
  ]),
  PieceCommuneSeed('WC', [
    'Porte',
    'Sol',
    'Plinthes',
    'Plafond',
    'Fenêtre',
    'Étagères',
    'WC',
    'Abattant',
    'Plomberie',
    "Mécanisme chasse d'eau",
    'Grille de ventilation',
    'Interrupteurs',
    'Éclairage',
    'Brosse WC',
    'Dérouleur papier',
  ]),
];

/// Noms des pièces communes standard (pour détecter si déjà créées).
final Set<String> kPiecesCommunesNoms =
    kPiecesCommunesSeed.map((p) => p.nom).toSet();

/// Nombre de pièces et d'articles d'inventaire que créera une sélection
/// (nom du modèle + quantité). [meuble] faux → aucune ligne d'inventaire ;
/// [minimal] → inventaire allégé. Pur : sert au récapitulatif du formulaire
/// **et** doit rester aligné sur ce que `CommonsSeeder.seedSelection` écrit.
({int pieces, int articles}) recapPiecesCommunes(
  Iterable<({String nom, int quantite})> selection, {
  required bool meuble,
  bool minimal = false,
}) {
  var pieces = 0;
  var articles = 0;
  for (final sel in selection) {
    final q = sel.quantite < 1 ? 1 : sel.quantite;
    pieces += q;
    if (!meuble) continue;
    final seed = kPiecesCommunesSeed.where((s) => s.nom == sel.nom).firstOrNull;
    if (seed != null) {
      articles += q * seed.equipementsPour(minimal: minimal).length;
    }
  }
  return (pieces: pieces, articles: articles);
}
