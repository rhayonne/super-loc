import 'package:habitafrance/data/models/demande_contact.dart';
import 'package:habitafrance/data/models/profile_card_data.dart';

/// Qui regarde la messagerie. **Seules** les différences réellement liées au
/// rôle vivent ici (source des données, libellés, droit de gérer une demande) —
/// tout le reste de l'écran est partagé, cf. [MessagerieView].
enum MessagerieRole { proprietaire, locataire }

/// Un onglet-filtre de la barre supérieure : un libellé + les statuts qu'il
/// regroupe. Le propriétaire pilote le statut détaillé d'une demande ; le
/// locataire, lui, n'a besoin que de « on m'a répondu ou pas ».
class MessagerieStatutFilter {
  final String label;
  final Set<StatutDemande> statuts;

  const MessagerieStatutFilter({required this.label, required this.statuts});

  bool matches(DemandeContactModel d) => statuts.contains(d.statut);

  @override
  bool operator ==(Object other) =>
      other is MessagerieStatutFilter &&
      other.label == label &&
      other.statuts.length == statuts.length &&
      other.statuts.containsAll(statuts);

  @override
  int get hashCode => Object.hash(label, statuts.length);
}

/// Tout ce qui change d'un profil à l'autre, en un seul endroit.
class MessagerieRoleConfig {
  final MessagerieRole role;

  const MessagerieRoleConfig(this.role);

  bool get isProprietaire => role == MessagerieRole.proprietaire;

  String get searchHint => isProprietaire
      ? 'Rechercher un locataire ou dans les messages…'
      : 'Rechercher un propriétaire ou dans les messages…';

  String get emptyTitle => isProprietaire
      ? 'Aucun message pour le moment.'
      : 'Aucune discussion pour le moment.';

  String get emptyHint => isProprietaire
      ? 'Les locataires intéressés par vos annonces apparaîtront ici.'
      : 'Depuis une annonce, cliquez sur « Entrer en contact » pour '
          'écrire au propriétaire.';

  /// Seul le propriétaire gère l'état d'une demande (vue / répondue / ignorée).
  bool get canManageStatut => isProprietaire;

  /// Onglets-filtres proposés (hors « Tous », toujours en tête).
  List<MessagerieStatutFilter> get filters => isProprietaire
      ? const [
          MessagerieStatutFilter(
              label: 'Nouveau', statuts: {StatutDemande.nouveau}),
          MessagerieStatutFilter(
              label: 'Non répondu', statuts: {StatutDemande.nonRepondu}),
          MessagerieStatutFilter(
              label: 'Répondu', statuts: {StatutDemande.repondu}),
          MessagerieStatutFilter(
              label: 'Ignoré', statuts: {StatutDemande.ignore}),
        ]
      : const [
          // Côté locataire, « nouveau » et « non répondu » sont la même
          // attente : le propriétaire n'a pas encore écrit.
          MessagerieStatutFilter(label: 'En attente', statuts: {
            StatutDemande.nouveau,
            StatutDemande.nonRepondu,
            StatutDemande.ignore,
          }),
          MessagerieStatutFilter(
              label: 'Répondu', statuts: {StatutDemande.repondu}),
        ];

  /// Libellé d'état affiché sur une ligne / une fiche, du point de vue du rôle.
  String statutLabel(DemandeContactModel d) => isProprietaire
      ? d.statut.label
      : (d.statut == StatutDemande.repondu ? 'Répondu' : 'En attente');
}

/// Filtre la liste : recherche libre (nom de l'interlocuteur **ou** contenu du
/// fil) + onglet de statut. Fonction pure → testable sans Supabase.
///
/// [profils] = fiches renvoyées par `demande_counterpart_profiles` (le serveur
/// a déjà retiré ce que chacun masque). On y cherche le **nom**, jamais les
/// coordonnées : chercher « 0612… » ne doit pas révéler à qui appartient un
/// numéro qu'on ne verrait pas à l'écran.
///
/// La recherche ne dépasse jamais ce que la RLS autorise déjà : elle n'opère
/// que sur les demandes chargées pour l'utilisateur courant et sur le texte de
/// leurs messages ([MessagesDatasource.searchableTextByDemande]).
List<DemandeContactModel> filterDemandes({
  required List<DemandeContactModel> demandes,
  Map<int, ProfileCardData> profils = const {},
  String query = '',
  Map<int, String> searchText = const {},
  MessagerieStatutFilter? statutFilter,
}) {
  final q = query.trim().toLowerCase();
  return demandes.where((d) {
    if (statutFilter != null && !statutFilter.matches(d)) return false;
    if (q.isEmpty) return true;
    final nom = (profils[d.id]?.fullName ?? '').toLowerCase();
    final bien = d.bienLabel.toLowerCase();
    final texte = (searchText[d.id] ?? '').toLowerCase();
    return nom.contains(q) || bien.contains(q) || texte.contains(q);
  }).toList();
}

/// Compteur par onglet, pour les pastilles des chips.
Map<String, int> countByFilter(
  List<DemandeContactModel> demandes,
  List<MessagerieStatutFilter> filters,
) {
  return {
    for (final f in filters) f.label: demandes.where(f.matches).length,
  };
}

/// **Navigation interne** de la messagerie (quelle demande est sélectionnée,
/// le fil est-il ouvert ?) — Dart pur, donc testable sans Supabase.
///
/// Cas qui a motivé l'extraction : un fil ouvert **directement** depuis une
/// annonce (« Discuter avec le propriétaire », « Ouvrir la discussion ») n'a pas
/// de liste « derrière lui » dans l'esprit de l'utilisateur ; sa flèche de
/// retour doit le ramener à la **liste des discussions** (pas à une fiche de
/// profil, ni rouvrir le fil en boucle).
class MessagerieNav {
  /// Demande sélectionnée (fiche de profil).
  final int? selectedId;

  /// Le fil prend la place de la liste.
  final bool chatOpen;

  /// Le fil courant a été ouvert depuis l'extérieur (annonce).
  final bool openedDirect;

  /// Dernière demande externe déjà ouverte : un même `initialDemandeId` n'est
  /// consommé **qu'une fois**, sinon chaque rechargement le rouvrirait.
  final int? consumedInitialId;

  const MessagerieNav({
    this.selectedId,
    this.chatOpen = false,
    this.openedDirect = false,
    this.consumedInitialId,
  });

  /// La demande externe [wanted] doit-elle être ouverte maintenant ?
  bool shouldOpenInitial(int? wanted) =>
      wanted != null && wanted != consumedInitialId && !chatOpen;

  /// Clic sur une ligne : fiche de profil.
  MessagerieNav select(int id) => MessagerieNav(
        selectedId: id,
        consumedInitialId: consumedInitialId,
      );

  /// Ouvre le fil de [id]. [direct] = demandé depuis l'extérieur (annonce).
  MessagerieNav openChat(int id, {bool direct = false}) => MessagerieNav(
        selectedId: id,
        chatOpen: true,
        openedDirect: direct,
        consumedInitialId: direct ? id : consumedInitialId,
      );

  /// Flèche de retour du fil : la liste. Un fil ouvert directement n'a pas de
  /// fiche « avant lui » : on désélectionne aussi, pour que le volet étroit
  /// montre la liste et non la fiche de profil.
  MessagerieNav closeChat() => MessagerieNav(
        selectedId: openedDirect ? null : selectedId,
        consumedInitialId: consumedInitialId,
      );

  /// Fiche de profil seule (« Voir le profil » depuis le fil).
  MessagerieNav showProfileOnly() => MessagerieNav(
        selectedId: selectedId,
        consumedInitialId: consumedInitialId,
      );

  /// Referme la fiche (volet) sans toucher au reste.
  MessagerieNav clearSelection() => MessagerieNav(
        chatOpen: chatOpen,
        openedDirect: openedDirect,
        consumedInitialId: consumedInitialId,
      );

  /// Retour explicite à la liste (clic sur « Mes discussions » dans le menu
  /// alors qu'on est déjà dans la messagerie).
  MessagerieNav reset() => MessagerieNav(consumedInitialId: consumedInitialId);
}
