/// Index d'**aide** de la recherche globale — Dart pur, testable sans widget.
///
/// La recherche de la barre latérale ne trouvait que des biens (immeubles,
/// chambres). Or une grande part des questions est « où est-ce que je fais … ? »
/// (rompre un bail, relancer un impayé, sortir une quittance). Cet index relie
/// des **mots courants** (avec leurs synonymes) à un **endroit de l'application**.
///
/// - La recherche ignore la casse et les accents (« resilier » trouve
///   « Résilier ») et tolère les terminaisons (« résilier » ↔ « résiliation »).
/// - [HelpDestination] décrit l'écran visé ; c'est l'**hôte** (le profil) qui sait
///   y naviguer. Sans callback pour une destination, l'interface n'affiche que
///   le texte « Où trouver : menu › … » ([HelpEntry.path]).
/// - Les chemins reprennent **exactement** les libellés des menus de l'app : si
///   un menu est renommé, mettre à jour ce fichier (le test vérifie la forme).
library;

/// À qui s'adresse une entrée.
enum HelpAudience { proprietaire, locataire }

/// Écran visé — l'hôte le traduit en navigation (section + sous-menu).
enum HelpDestination {
  // Propriétaire
  vueGenerale,
  gestionImmeubles,
  gestionChambres,
  gestionInventaire,
  gestionLots,
  agenda,
  fournisseurs,
  edlVision,
  edlEntree,
  edlSortie,
  edlVetuste,
  financesVue,
  financesRecettes,
  financesFactures,
  documentationVue,
  documentationBaux,
  documentationSignature,
  documentationArchives,
  interactionsMessages,
  monProfil,
  // Locataire
  locataireEdl,
  locataireFinances,
  locataireBaux,
  locataireGarants,
  locataireDossier,
  locataireDiscussions,
}

/// Destinations que le **profil propriétaire** sait ouvrir (clic dans les
/// résultats d'aide de la recherche). Source unique : l'hôte
/// (`proprietaire_profil.dart`) et le test (« toute entrée d'aide propriétaire
/// est navigable ») la partagent — ajouter une destination propriétaire sans
/// l'ajouter ici fait échouer le test, au lieu de laisser un lien mort.
const Set<HelpDestination> kProprietaireHelpDestinations = {
  HelpDestination.vueGenerale,
  HelpDestination.gestionImmeubles,
  HelpDestination.gestionChambres,
  HelpDestination.gestionInventaire,
  HelpDestination.gestionLots,
  HelpDestination.agenda,
  HelpDestination.fournisseurs,
  HelpDestination.edlVision,
  HelpDestination.edlEntree,
  HelpDestination.edlSortie,
  HelpDestination.edlVetuste,
  HelpDestination.financesVue,
  HelpDestination.financesRecettes,
  HelpDestination.financesFactures,
  HelpDestination.documentationVue,
  HelpDestination.documentationBaux,
  HelpDestination.documentationSignature,
  HelpDestination.documentationArchives,
  HelpDestination.interactionsMessages,
  HelpDestination.monProfil,
};

/// Une réponse « où trouver ça ».
class HelpEntry {
  final String id;

  /// Titre court, à la forme d'une action (« Rompre le bail »).
  final String title;

  /// Chemin lisible : « État des lieux › Entrée › onglet Bail ».
  final String path;

  /// Phrase d'aide affichée sous le titre.
  final String hint;

  /// Mots/expressions déclencheurs (synonymes). Casse et accents sans effet.
  final List<String> keywords;

  final HelpDestination destination;
  final HelpAudience audience;

  const HelpEntry({
    required this.id,
    required this.title,
    required this.path,
    required this.hint,
    required this.keywords,
    required this.destination,
    this.audience = HelpAudience.proprietaire,
  });
}

/// Minuscules + accents retirés (français) pour comparer sans surprise.
String foldHelp(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString();
}

/// Mots de la requête, sans les mots vides trop courts (« le », « de », « un »…).
List<String> _tokens(String q) => foldHelp(q)
    .split(RegExp(r"[^a-z0-9]+"))
    .where((t) => t.length >= 2)
    .toList();

/// Le [token] est-il « dans » le [haystack] ? Tolère un mot dont seule la
/// terminaison diffère (résilier/résiliation : on retire jusqu'à 3 lettres
/// finales si le mot reste d'au moins 5 lettres).
bool _tokenMatches(String token, String haystack) {
  if (haystack.contains(token)) return true;
  for (var cut = 1; cut <= 3; cut++) {
    final stem = token.length - cut;
    if (stem < 5) break;
    if (haystack.contains(token.substring(0, stem))) return true;
  }
  return false;
}

/// Entrées d'aide correspondant à [query] (toutes les formes de mots doivent
/// se retrouver), les plus pertinentes d'abord. [limit] borne le résultat.
List<HelpEntry> searchHelp(
  String query, {
  HelpAudience audience = HelpAudience.proprietaire,
  int limit = 5,
  List<HelpEntry>? entries,
}) {
  final tokens = _tokens(query);
  if (tokens.isEmpty) return const [];
  final scored = <(HelpEntry, int)>[];
  for (final e in entries ?? kHelpEntries) {
    if (e.audience != audience) continue;
    final title = foldHelp(e.title);
    final hay = '$title ${e.keywords.map(foldHelp).join(' ')}';
    if (!tokens.every((t) => _tokenMatches(t, hay))) continue;
    // Un mot trouvé dans le titre pèse plus que dans les synonymes.
    final score = tokens.where((t) => _tokenMatches(t, title)).length;
    scored.add((e, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2)); // tri stable : ordre du catalogue
  return [for (final s in scored.take(limit)) s.$1];
}

/// Catalogue. **Chemins = libellés réels des menus** (voir `proprietaire_profil`
/// et `locataire_profil`).
const List<HelpEntry> kHelpEntries = [
  // ── Propriétaire ──────────────────────────────────────────────────────────
  HelpEntry(
    id: 'rompre-bail',
    title: 'Rompre le bail',
    path: 'État des lieux › Entrée › ouvrir l\'EDL › onglet Bail › Rompre le bail',
    hint: "Nécessite un état des lieux de sortie finalisé et signé par le locataire.",
    keywords: [
      'résilier', 'résiliation', 'rompre', 'rupture', 'congé', 'préavis',
      'fin de bail', 'départ du locataire', 'acte de résiliation',
    ],
    destination: HelpDestination.edlEntree,
  ),
  HelpEntry(
    id: 'edl-sortie',
    title: 'État des lieux de sortie',
    path: 'État des lieux › Sortie › Nouveau',
    hint: "Se crée à partir d'un état des lieux d'entrée finalisé.",
    keywords: ['sortie', 'départ', 'quitter', 'fin de location', 'EDL sortie'],
    destination: HelpDestination.edlSortie,
  ),
  HelpEntry(
    id: 'edl-entree',
    title: "État des lieux d'entrée",
    path: 'État des lieux › Nouveau',
    hint: "Choisissez l'immeuble (et la chambre en colocation), puis le locataire.",
    keywords: [
      'créer un état des lieux', 'nouvel EDL', 'entrée', 'emménagement',
      'edl', 'finaliser',
    ],
    destination: HelpDestination.edlVision,
  ),
  HelpEntry(
    id: 'inviter-locataire',
    title: 'Inviter un locataire',
    path: 'État des lieux › Nouveau › Enregistrer un nouveau locataire '
        '(ou Vue générale › Inviter un locataire)',
    hint: "Le locataire reçoit un e-mail avec un lien d'activation valable 24 h et choisit lui-même son mot de passe. « Renvoyer » envoie un nouveau lien.",
    keywords: [
      'inviter', 'nouveau locataire', 'ajouter un locataire', 'créer un locataire',
      'compte locataire', 'colocataire', 'invitation', 'renvoyer',
    ],
    destination: HelpDestination.edlVision,
  ),
  HelpEntry(
    id: 'bail',
    title: 'Générer et signer le bail',
    path: 'Documentation › Baux',
    hint: "Le bail part de l'EDL d'entrée finalisé et se signe séparément par les deux parties.",
    keywords: ['bail', 'contrat de location', 'signer le bail', 'garant', 'caution'],
    destination: HelpDestination.documentationBaux,
  ),
  HelpEntry(
    id: 'signature',
    title: 'Créer ma signature',
    path: 'Documentation › Ma signature',
    hint: 'Votre signature est réutilisée pour les EDL et les baux.',
    keywords: ['signature', 'signer', 'paraphe'],
    destination: HelpDestination.documentationSignature,
  ),
  HelpEntry(
    id: 'archives',
    title: 'Contrats archivés',
    path: 'Documentation › Archives',
    hint: 'Les anciens contrats, en lecture seule.',
    keywords: ['archives', 'ancien bail', 'contrat terminé', 'historique des baux'],
    destination: HelpDestination.documentationArchives,
  ),
  HelpEntry(
    id: 'relances',
    title: 'Relances automatiques',
    path: 'Mon Profil › Relances automatiques',
    hint: "Activées par défaut : les échéances dépassées passent « en retard » et le locataire est relancé.",
    keywords: [
      'relance', 'relancer', 'rappel', 'rappeler', 'retard', 'impayé',
      'échéance dépassée', 'désactiver les relances',
    ],
    destination: HelpDestination.monProfil,
  ),
  HelpEntry(
    id: 'quittance',
    title: 'Quittance de loyer / reçu',
    path: 'Finances › Recettes › « Voir la quittance » / « Voir le reçu » sur la ligne payée',
    hint: "Disponible une fois le paiement soldé (statut « Reçu »). « Voir la quittance » pour un loyer, « Voir le reçu » pour un dépôt ou un acompte. Dans le menu « trois points » de la ligne, « Prévenir » avertit le locataire.",
    keywords: [
      'quittance', 'reçu', 'justificatif', 'attestation de paiement',
      'reçu de dépôt', 'pdf loyer',
    ],
    destination: HelpDestination.financesRecettes,
  ),
  HelpEntry(
    id: 'marquer-recu',
    title: 'Marquer un loyer reçu',
    path: 'Finances › Recettes › Marquer reçu',
    hint: "Aussi « Enregistrer un paiement » pour un acompte.",
    keywords: [
      'encaisser', 'marquer reçu', 'loyer payé', 'paiement reçu', 'échéance',
      'loyer', 'dépôt de garantie', 'caution',
    ],
    destination: HelpDestination.financesRecettes,
  ),
  HelpEntry(
    id: 'facture',
    title: 'Ajouter une dépense / facture',
    path: 'Finances › Dépenses / Factures › Ajouter',
    hint: 'Les fournisseurs se gèrent dans le menu Fournisseurs.',
    keywords: ['facture', 'dépense', 'travaux', 'charge', 'fournisseur', 'comptabilité'],
    destination: HelpDestination.financesFactures,
  ),
  HelpEntry(
    id: 'fournisseurs',
    title: 'Fournisseurs',
    path: 'Fournisseurs',
    hint: 'Plombier, syndic, assurance… avec leurs coordonnées de paiement.',
    keywords: ['fournisseur', 'plombier', 'syndic', 'artisan', 'prestataire'],
    destination: HelpDestination.fournisseurs,
  ),
  HelpEntry(
    id: 'chambre',
    title: 'Enregistrer une chambre',
    path: 'Gestion Immobilière › Mes Chambres › Ajouter une chambre',
    hint: "Une chambre appartient toujours à un immeuble : créez d'abord l'immeuble.",
    keywords: ['ajouter une chambre', 'nouvelle chambre', 'créer une chambre', 'loyer', 'photos'],
    destination: HelpDestination.gestionChambres,
  ),
  HelpEntry(
    id: 'immeuble',
    title: 'Enregistrer un immeuble',
    path: 'Gestion Immobilière › Mes Propriétés › Ajouter',
    hint: "Adresse, type de bail, photos et pièces communes.",
    keywords: ['ajouter un immeuble', 'nouvel immeuble', 'créer un bien', 'propriété', 'logement'],
    destination: HelpDestination.gestionImmeubles,
  ),
  HelpEntry(
    id: 'supprimer-immeuble',
    title: "Supprimer un immeuble",
    path: "Gestion Immobilière › Mes Propriétés › ouvrir l'immeuble › Supprimer l'immeuble",
    hint: "Impossible s'il a un état des lieux, bail, recette, facture ou demande ; sinon « Désactiver ».",
    keywords: ['supprimer', 'effacer', 'retirer un immeuble', 'désactiver un immeuble'],
    destination: HelpDestination.gestionImmeubles,
  ),
  HelpEntry(
    id: 'inventaire',
    title: 'Inventaire des meubles',
    path: 'Gestion Immobilière › Inventaire',
    hint: "Meubles des chambres et des pièces communes ; ils alimentent l'état des lieux.",
    keywords: ['inventaire', 'meuble', 'équipement', 'électroménager', 'mobilier'],
    destination: HelpDestination.gestionInventaire,
  ),
  HelpEntry(
    id: 'lots',
    title: 'Lots de copropriété',
    path: 'Gestion Immobilière › Lots',
    hint: 'Catalogue des lots, tantièmes et syndic.',
    keywords: ['lot', 'copropriété', 'tantièmes', 'syndic', 'cave', 'parking'],
    destination: HelpDestination.gestionLots,
  ),
  HelpEntry(
    id: 'vetuste',
    title: 'Vétusté et réparations locatives',
    path: 'État des lieux › Vétusté',
    hint: "Barème par catégorie et décompte à la sortie.",
    keywords: ['vétusté', 'réparation', 'dégradation', 'décompte', 'barème', 'retenue sur caution'],
    destination: HelpDestination.edlVetuste,
  ),
  HelpEntry(
    id: 'agenda',
    title: 'Rendez-vous et visites',
    path: 'Agenda',
    hint: "Créneaux, plages d'ouverture et invitation par e-mail.",
    keywords: ['rendez-vous', 'visite', 'agenda', 'créneau', 'calendrier', 'plage'],
    destination: HelpDestination.agenda,
  ),
  HelpEntry(
    id: 'messages',
    title: 'Messages et demandes de contact',
    path: 'Interactions › Messages',
    hint: 'Discussions avec les locataires qui vous ont contacté.',
    keywords: ['message', 'discussion', 'contact', 'demande', 'répondre', 'chat', 'candidat'],
    destination: HelpDestination.interactionsMessages,
  ),
  HelpEntry(
    id: 'mot-de-passe',
    title: 'Changer mon mot de passe',
    path: 'Mon Profil › Mot de passe',
    hint: "En cas d'oubli, utilisez « Mot de passe oublié » sur la page de connexion.",
    keywords: ['mot de passe', 'password', 'identifiant', 'sécurité du compte'],
    destination: HelpDestination.monProfil,
  ),
  HelpEntry(
    id: 'paiement-profil',
    title: 'Mes moyens de paiement (IBAN, Wero, PayPal)',
    path: 'Mon Profil › Mes moyens de paiement',
    hint: "Vos coordonnées, visibles seulement par vous.",
    keywords: ['iban', 'rib', 'wero', 'paypal', 'virement', 'coordonnées bancaires'],
    destination: HelpDestination.monProfil,
  ),
  HelpEntry(
    id: 'theme',
    title: 'Thème clair / sombre',
    path: 'Mon Profil › Apparence (ou interrupteur sous le logo)',
    hint: 'Le choix est mémorisé sur votre compte.',
    keywords: ['thème', 'sombre', 'mode nuit', 'apparence', 'couleurs', 'dark'],
    destination: HelpDestination.monProfil,
  ),

  // ── Locataire ─────────────────────────────────────────────────────────────
  HelpEntry(
    id: 'loc-edl',
    title: 'Signer mon état des lieux',
    path: "État des lieux › Vision générale › Accepter et signer l'état des lieux",
    hint: "Ajoutez vos observations, puis « Accepter et signer ».",
    keywords: ['signer', 'état des lieux', 'accepter', 'observation', 'edl', 'signature'],
    destination: HelpDestination.locataireEdl,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-bail',
    title: 'Mon bail',
    path: 'Documents › Mes baux',
    hint: 'Consultez et signez votre bail.',
    keywords: ['bail', 'contrat', 'signer le bail'],
    destination: HelpDestination.locataireBaux,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-garant',
    title: 'Enregistrer un garant',
    path: 'Documents › Garants',
    hint: "Obligatoire pour louer ; un garant actif est repris dans le bail.",
    keywords: ['garant', 'caution', 'cautionnaire'],
    destination: HelpDestination.locataireGarants,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-echeances',
    title: 'Mes loyers et échéances',
    path: 'Finances',
    hint: 'Loyers, dépôt de garantie, remboursements et quittances.',
    keywords: ['loyer', 'échéance', 'payer', 'quittance', 'reçu', 'dépôt de garantie', 'remboursement', 'retard'],
    destination: HelpDestination.locataireFinances,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-dossier',
    title: 'Mon dossier de location',
    path: 'Documents › Mon dossier',
    hint: 'Pièces justificatives à partager avec un propriétaire.',
    keywords: ['dossier', 'documents', 'pièce justificative', 'candidature', 'justificatif'],
    destination: HelpDestination.locataireDossier,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-discussions',
    title: 'Mes discussions',
    path: 'Interactions › Mes discussions',
    hint: 'Échanges avec les propriétaires.',
    keywords: ['message', 'discussion', 'contact', 'propriétaire', 'écrire'],
    destination: HelpDestination.locataireDiscussions,
    audience: HelpAudience.locataire,
  ),
  HelpEntry(
    id: 'loc-mot-de-passe',
    title: 'Changer mon mot de passe',
    path: 'Mon Profil › Mot de passe',
    hint: "En cas d'oubli, utilisez « Mot de passe oublié » sur la page de connexion.",
    keywords: ['mot de passe', 'password'],
    destination: HelpDestination.monProfil,
    audience: HelpAudience.locataire,
  ),
];
