/// Breakpoints **centralisés** du projet (ordinateur + tablette ; prêt Android).
///
/// Pourquoi : les écrans utilisaient des seuils en dur disparates (`< 600`,
/// `< 720`, `< 800`, `< 900`…), ce qui rendait le comportement imprévisible —
/// surtout en **tablette portrait** (~768–834 px). On regroupe tout ici.
///
/// Règle du projet : décider la mise en page d'après la **largeur du composant**
/// (`LayoutBuilder`), pas la largeur de la fenêtre (`MediaQuery`) — la sidebar
/// consomme une partie de l'écran. Utiliser [classOf]/[isCompact] avec la
/// `maxWidth` des contraintes du `LayoutBuilder`.
class AppBreakpoints {
  AppBreakpoints._();

  /// En dessous : une seule colonne, listes en **cartes** (mobile + tablette
  /// portrait étroite). Couvre le portrait des tablettes courantes.
  static const double compact = 600;

  /// En dessous : densité réduite (2 colonnes, tableaux condensés). Au-dessus :
  /// pleine densité « bureau ».
  static const double medium = 900;

  /// Au-delà : très grand écran (3+ colonnes possibles).
  static const double expanded = 1200;

  /// Seuil **tableau → cartes** : en dessous, une `DataTable`/ligne dense doit
  /// devenir une liste de cartes verticales (lisible et tactile en tablette).
  static const double tableToCards = medium;

  /// Seuil **tableau → cartes** des tableaux de **recettes** (Recettes du
  /// propriétaire, « Mes Finances » du locataire) : 8-9 colonnes dont Statut /
  /// Réception / Actions à droite. En dessous de ~1300 px le tableau débordait
  /// et poussait Actions hors écran sans indice de défilement (W4-14) — les
  /// cartes prennent le relais plus tôt que [tableToCards].
  static const double recettesTableToCards = 1300;

  /// Seuil **tableau → cartes** du tableau d'états des lieux du **locataire** :
  /// sa colonne d'actions (bouton « État des lieux » + bouton principal sur 2
  /// lignes, 44 px de haut) prend ~250 px ; sous 1000 px les colonnes Immeuble
  /// / Propriétaire n'avaient plus que ~50 px. Les cartes prennent le relais.
  static const double edlLocataireTableToCards = 1000;

  /// Seuil **tableau → cartes** du tableau d'états des lieux du **propriétaire**
  /// (Vision générale / Entrée / Sortie) : 8 colonnes de largeur fixe + actions
  /// (~690 px) ne laissent, avec la sidebar déployée (contenu ≈ 1008 px pour une
  /// fenêtre de 1248 px), que ~50 px à la colonne IMMEUBLE (« Luc… »). Les
  /// cartes prennent le relais en dessous de 1300 px, comme pour les recettes.
  static const double edlProprietaireTableToCards = 1300;

  /// Vrai si le tableau d'EDL du propriétaire doit s'afficher en **cartes**
  /// pour une [width] de composant donnée (largeur réelle, pas de la fenêtre).
  static bool edlProprietaireUsesCards(double width) =>
      width < edlProprietaireTableToCards;

  /// Fiches d'**état des lieux** : largeur (de la zone de contenu, pas de la
  /// fenêtre) à partir de laquelle les cartes BIEN · LOCATAIRE · DATES tiennent
  /// sur **trois** colonnes. En dessous, la colonne LOCATAIRE était écrasée
  /// (« Adresse non communiquée » une lettre par ligne vers 1050 px de fenêtre).
  static const double edlFicheTroisColonnes = 1050;

  /// Fiches d'état des lieux : en dessous de cette largeur de contenu, les
  /// cartes sont **empilées** ; entre ce seuil et [edlFicheTroisColonnes] :
  /// deux colonnes (BIEN | LOCATAIRE) puis DATES pleine largeur dessous.
  static const double edlFicheDeuxColonnes = 720;

  /// Hauteur/largeur minimale d'une cible tactile confortable (Material/Android
  /// recommandent 48 dp ; on accepte 44 dp minimum sur les actions secondaires).
  static const double minTouchTarget = 48;

  static bool isCompact(double width) => width < compact;
  static bool isMedium(double width) => width >= compact && width < medium;
  static bool isExpanded(double width) => width >= medium;

  /// Nombre de colonnes suggéré pour une grille de cartes selon la largeur.
  static int gridColumns(double width) {
    if (width < compact) return 1;
    if (width < medium) return 2;
    if (width < expanded) return 3;
    return 4;
  }
}
