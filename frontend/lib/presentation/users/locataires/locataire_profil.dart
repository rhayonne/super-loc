import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/presentation/archives/contrat_archives_view.dart';
import 'package:habitafrance/presentation/widgets/app_empty_state.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/presentation/widgets/change_password_section.dart';
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/inventaire.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/datasources/garants.dart';
import 'package:habitafrance/presentation/widgets/locataire_help_card.dart';
import 'package:habitafrance/presentation/widgets/readiness_checklist.dart';
import 'package:habitafrance/presentation/widgets/theme_picker.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/notifications.dart';
import 'package:habitafrance/data/datasources/payment_methods.dart';
import 'package:habitafrance/data/datasources/recettes.dart';
import 'package:habitafrance/data/models/bail_paiement.dart';
import 'package:habitafrance/presentation/widgets/comment_payer_card.dart';
import 'package:habitafrance/presentation/widgets/locataire_recettes_view.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/chambre_disponibilite.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/garant.dart';
import 'package:habitafrance/data/models/notification_model.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/chambres/chambre_card.dart';
import 'package:habitafrance/presentation/chambres/chambre_conditions.dart';
import 'package:habitafrance/presentation/widgets/permission_gate.dart';
import 'package:habitafrance/presentation/widgets/private_image.dart';
import 'package:habitafrance/presentation/widgets/signature_manager.dart';
import 'package:habitafrance/presentation/widgets/edl_filter_bar.dart';
import 'package:habitafrance/presentation/widgets/bail_requirements_dialog.dart';
import 'package:habitafrance/presentation/widgets/edl_parcours_badge.dart';
import 'package:habitafrance/presentation/widgets/edl_signature_flow.dart';
import 'package:habitafrance/presentation/users/proprietaires/etat_de_lieux_page.dart';
import 'package:habitafrance/presentation/messagerie/messagerie_model.dart';
import 'package:habitafrance/presentation/messagerie/messagerie_view.dart';
import 'package:habitafrance/presentation/widgets/notifications_panel.dart';
import 'package:habitafrance/presentation/widgets/payment_methods_section.dart';
import 'package:habitafrance/presentation/widgets/profile_section_card.dart';
import 'package:habitafrance/presentation/widgets/profile_address_section.dart';
import 'package:habitafrance/presentation/widgets/profile_visibility_section.dart';
import 'package:habitafrance/data/datasources/messages.dart';
import 'package:habitafrance/presentation/chambres/chambre_detail_page.dart';
import 'package:habitafrance/presentation/nav/app_nav_sidebar.dart';
import 'package:habitafrance/presentation/nav/app_sidebar.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/users/locataires/garants_page.dart';
import 'package:habitafrance/presentation/users/locataires/mon_dossier_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_preview_page.dart';
import 'package:habitafrance/presentation/widgets/edl_locataire_empty_state.dart';
import 'package:habitafrance/data/models/bail_notifications.dart';
import 'package:habitafrance/presentation/widgets/bail_signature_flow.dart';
import 'package:habitafrance/data/models/map_poi.dart';
import 'package:habitafrance/presentation/home/listings_map_view.dart';
import 'package:habitafrance/presentation/home/listings_model.dart';
import 'package:habitafrance/presentation/widgets/filter_panel.dart';
import 'package:habitafrance/presentation/widgets/locataire_parcours.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/presentation/widgets/parcours_sections.dart';
import 'package:habitafrance/presentation/widgets/map_mode_toggle.dart';
import 'package:habitafrance/presentation/widgets/map_poi_filter_button.dart';
import 'package:habitafrance/presentation/widgets/phone_missing_hint.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:habitafrance/presentation/widgets/profile_edit_guard.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/utils/signature_pad.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/theme/app_tab_bar.dart';

class LocataireProfilPage extends StatefulWidget {
  const LocataireProfilPage({super.key});

  @override
  State<LocataireProfilPage> createState() => _LocataireProfilPageState();
}

class _LocataireProfilPageState extends State<LocataireProfilPage>
    with RealtimeRefreshMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _contentKey = GlobalKey();
  late final SidebarXController _navCtrl;

  /// Données chargées (chambres + profil) ; null tant que le 1ᵉʳ chargement
  /// n'est pas terminé.
  _LocBundle? _data;
  Object? _error;

  /// Compteurs « à traiter » pour les pastilles de menu (mis à jour au chargement
  /// et sur changement Realtime).
  int _edlBadge = 0; // EDL finalisés non signés
  int _msgBadge = 0; // notifications non lues
  List<EtatDesLieuxModel> _pendingEdls = const [];
  List<EtatDesLieuxModel> _pendingBails = const [];
  List<NotificationModel> _unreadNotifs = const [];

  /// Toutes les notifications (lues comprises) — historique du tableau de bord.
  List<NotificationModel> _allNotifs = const [];

  /// Au moins un bail du locataire est « avec garant » (`bail_avec_garant`).
  /// Seulement alors l'item garant figure (et est obligatoire) dans la checklist.
  bool _garantRequired = false;

  /// État courant pour la checklist « Conditions pour louer ».
  bool _hasSignature = false;
  bool _hasGarant = false;

  /// Le dossier contient-il une pièce d'identité ? `null` = inconnu (lecture
  /// échouée) → l'élément facultatif « Documents du dossier » n'est pas montré.
  bool? _hasIdentityDoc;

  /// Onglet initial de la section Documents (0 = Baux, 1 = Garants) — utilisé
  /// pour ouvrir directement les Garants depuis le raccourci du tableau de bord.

  int? _selectedChambreId;

  /// Fil à ouvrir d'emblée dans « Mes discussions » (arrivée depuis une
  /// annonce déjà contactée). Remis à null une fois consommé.
  int? _openDemandeId;

  /// Incrémenté quand « Mes discussions » est recliqué dans le menu alors
  /// qu'on y est déjà (ex. dans un fil) : la messagerie revient à sa liste.
  int _messagesResetToken = 0;

  /// Dernier index de menu sélectionné (pour ne rafraîchir que sur un vrai
  /// changement de section, pas au collapse/expand de la sidebar).
  // Source de vérité de la section courante (le sidebar personnalisé pilote via
  // onTap, plus par selectedIndex).
  int _navIndex = _idxDashboard;
  // Sous-onglet de la section Documents (0 = Mes baux, 1 = Garants).
  int _docSub = 0;
  // Sous-onglet État des lieux (0 = Vision générale, 1 = Entrée, 2 = Sortie).
  int _edlSub = 0;

  // Ordre du menu : Rechercher location (0) · Tableau de bord (1) ·
  // État des lieux (2) · Messages (3) · Documents (4) · Finances (5) ·
  // Mon Profil (6).
  static const _idxChambres = 0;
  static const _idxDashboard = 1;
  static const _idxEdl = 2;
  static const _idxMessages = 3;
  static const _idxDocuments = 4;
  static const _idxFinances = 5;
  static const _idxProfil = 6;

  @override
  Set<String> get watchedEntities => {'notifications', 'edl', 'messages'};

  @override
  void onRealtimeChange() => _refresh();

  @override
  void initState() {
    super.initState();
    // Atterrissage par défaut sur le Tableau de bord (ce qui est en attente).
    _navCtrl = SidebarXController(selectedIndex: 0, extended: true);
    _refresh();
  }

  @override
  void dispose() {
    _navCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final uid = AuthService.currentUser?.id ?? '';
    try {
      final results = await Future.wait([
        ChambresDatasource.listAll(),
        AuthService.loadCurrentProfile(),
        EtatDesLieuxDatasource.listForLocataire(uid),
        NotificationsDatasource.listByOwner(refresh: true),
        GarantsDatasource.activeByLocataire(uid),
        SignaturesDatasource.getSavedUrl(),
        MessagesDatasource.unreadCount(refresh: true),
        // Best-effort : un échec ici ne doit pas faire tomber le tableau de bord.
        DocumentsLocataireDatasource.listForLocataire(uid)
            .then<bool?>((d) => d.any((x) => x.typeCode == 'piece_identite'))
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      final all = results[0] as List<ChambreModel>;
      final profile = results[1] as UsersClient?;
      final edls = results[2] as List<EtatDesLieuxModel>;
      final notifs = results[3] as List<NotificationModel>;
      final garants = results[4] as List<GarantModel>;
      final signatureUrl = results[5] as String?;
      final msgNonLus = results[6] as int;
      final hasIdentity = results[7] as bool?;
      // Les chambres louées restent visibles dans la recherche (le locataire
      // peut vouloir repérer ce qui va bientôt se libérer) — le filtre
      // « Disponibilité » de _ChambresSection permet de les masquer.
      final available = all.where((c) => c.isActive).toList();
      final pending = edls
          .where(
            (e) => e.situation == SituationEdl.finalise && !e.locataireAccepte,
          )
          .toList();
      // Baux à signer : l'EDL est signé des DEUX parties (annexe complète) mais
      // le locataire n'a pas encore signé le bail (document distinct).
      final pendingBails = edls
          .where(
            (e) =>
                e.typeEdl == 'entree' &&
                e.edlFullySigned &&
                !e.bailSignedBy('locataire'),
          )
          .toList();
      final unread = notifs.where((n) => !n.isRead).toList();
      // Un garant n'est exigé que si un bail du locataire est « avec garant »
      // (null = pas encore choisi → on ne l'exige pas).
      final garantExige = garantRequired(edls.map((e) => e.bailAvecGarant));
      setState(() {
        _data = _LocBundle(
          available: available,
          total: all.length,
          profile: profile,
        );
        _pendingEdls = pending;
        _pendingBails = pendingBails;
        _unreadNotifs = unread;
        _allNotifs = notifs;
        _edlBadge = pending.length + pendingBails.length;
        // « Interactions » = messages de chat non lus uniquement — les
        // notifications proprement dites vivent désormais dans le Tableau de
        // bord (pas comptées dans la pastille du menu Interactions).
        _msgBadge = msgNonLus;
        _garantRequired = garantExige;
        _hasSignature = signatureUrl != null;
        _hasGarant = garants.isNotEmpty;
        _hasIdentityDoc = hasIdentity;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Change de section (piloté par le sidebar personnalisé). Revenir sur le
  /// tableau de bord recharge la checklist « Conditions pour louer ».
  void _go(int idx) {
    final changed = idx != _navIndex;
    setState(() {
      if (!changed && idx == _idxMessages) _messagesResetToken++;
      _navIndex = idx;
      _selectedChambreId = null;
    });
    if (changed && idx == _idxDashboard) _refresh();
  }

  Future<void> _doLogout() async {
    await AuthService.signOut();
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
    }
  }

  void _goToChambres() => _go(_idxChambres);
  void _goToEdl() => _go(_idxEdl);

  void _goToProfil() => _go(_idxProfil);

  /// Documents › Mon dossier (les pièces à fournir) — distinct de Mon Profil.
  void _goToDossier() {
    setState(() => _docSub = 3);
    _go(_idxDocuments);
  }

  /// Destination d'une étape de la frise « du contact au bail ».
  void _onParcoursAction(ParcoursAction a) {
    switch (a.kind) {
      case ParcoursActionKind.openEdl:
        _goToEdl();
      case ParcoursActionKind.openFinances:
        _go(_idxFinances);
      case ParcoursActionKind.openSearch:
        _goToChambres();
      case ParcoursActionKind.openDiscussion:
        if (a.demandeId != null) _openDiscussion(a.demandeId!);
      case ParcoursActionKind.none:
        break;
    }
  }

  /// Ouvre le pop-up de création de signature et l'enregistre comme signature
  /// par défaut, puis rafraîchit la checklist.
  Future<void> _createSignature() async {
    final res = await showSignatureDialog(context);
    if (res == null || !mounted) return;
    try {
      await SignaturesDatasource.saveUrl(res.url);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    }
  }

  /// Ouvre la section Documents directement sur « Mes baux » (sous-menu 0).
  void _goToBaux() {
    setState(() => _docSub = 0);
    _go(_idxDocuments);
  }

  /// Ouvre la section Documents directement sur le sous-menu « Garants ».
  void _goToGarants() {
    setState(() => _docSub = 1);
    _go(_idxDocuments);
  }

  /// Un EDL/bail a changé depuis l'espace « État des lieux » (acceptation,
  /// signature du bail, fermeture d'une fiche) : on invalide le cache des EDL
  /// puis on recharge le tableau de bord (titre, bouton principal, pastilles),
  /// qui sinon garderait l'ancien état.
  void _onEdlChanged() {
    EtatDesLieuxDatasource.invalidate();
    _refresh();
  }

  Future<void> _markNotifRead(NotificationModel n) async {
    if (!n.isRead) await NotificationsDatasource.markRead(n.id);
    await _refresh();
  }

  /// Tap sur une notification (Tableau de bord) : marque comme lue + ouvre le
  /// pop-up des documents requis du bail pour celles liées à un EDL.
  Future<void> _onNotifTap(NotificationModel n) async {
    await _markNotifRead(n);
    if (!mounted) return;
    // Bail à signer / signé → liste des états des lieux (le bail se signe depuis
    // la fiche) ; échéances créées → Finances.
    switch (bailNotifTarget(n.type)) {
      case BailNotifTarget.edl:
        _goToEdl();
        return;
      case BailNotifTarget.finances:
        _go(_idxFinances);
        return;
      case BailNotifTarget.none:
        break;
    }
    const bailTypes = {
      'bail_garant_requis',
      'bail_remplissage',
      'edl_a_signer',
    };
    if (n.etatDeLieuxId != null && bailTypes.contains(n.type)) {
      await showBailRequirementsDialog(
        context,
        edlId: n.etatDeLieuxId!,
        asProprietaire: false,
      );
      if (mounted) await _refresh();
    }
  }

  Future<void> _markAllNotifsRead() async {
    await NotificationsDatasource.markAllRead();
    await _refresh();
  }

  Widget _buildSidebar({required bool isNarrow}) {
    void go(int idx) {
      if (isNarrow) Navigator.of(context).pop();
      _go(idx);
    }

    void goDoc(int sub) {
      if (isNarrow) Navigator.of(context).pop();
      setState(() => _docSub = sub);
      _go(_idxDocuments);
    }

    void goEdl(int sub) {
      if (isNarrow) Navigator.of(context).pop();
      setState(() => _edlSub = sub);
      _go(_idxEdl);
    }

    return AppNavSidebar(
      controller: _navCtrl,
      showToggleButton: !isNarrow,
      userEmail: AuthService.currentUser?.email,
      userTypeLabel: 'Locataire',
      entries: [
        // Label court : un libellé trop long dépasse la largeur de la sidebar
        // (240 px) une fois en gras (sélectionné). Le titre de page reste long.
        NavEntry(
          icon: Icons.search_outlined,
          label: 'Rechercher location',
          selected: _navIndex == _idxChambres,
          onTap: () => go(_idxChambres),
        ),
        NavEntry(
          icon: Icons.dashboard_outlined,
          label: 'Tableau de bord',
          selected: _navIndex == _idxDashboard,
          onTap: () => go(_idxDashboard),
        ),
        NavEntry(
          icon: Icons.assignment_outlined,
          label: 'État des lieux',
          count: _edlBadge,
          selected: _navIndex == _idxEdl,
          onTap: () => go(_idxEdl),
          children: [
            NavChild(
              label: 'Vision générale',
              selected: _navIndex == _idxEdl && _edlSub == 0,
              onTap: () => goEdl(0),
            ),
            NavChild(
              label: 'Entrée',
              selected: _navIndex == _idxEdl && _edlSub == 1,
              onTap: () => goEdl(1),
            ),
            NavChild(
              label: 'Sortie',
              selected: _navIndex == _idxEdl && _edlSub == 2,
              onTap: () => goEdl(2),
            ),
          ],
        ),
        NavEntry(
          icon: Icons.payments_outlined,
          label: 'Finances',
          selected: _navIndex == _idxFinances,
          onTap: () => go(_idxFinances),
        ),
        NavEntry(
          icon: Icons.mail_outline,
          label: 'Interactions',
          count: _msgBadge,
          selected: _navIndex == _idxMessages,
          onTap: () => go(_idxMessages),
          children: [
            NavChild(
              label: 'Mes discussions',
              selected: _navIndex == _idxMessages,
              count: _msgBadge,
              onTap: () => go(_idxMessages),
            ),
          ],
        ),
        NavEntry(
          icon: Icons.folder_outlined,
          label: 'Documents',
          selected: _navIndex == _idxDocuments,
          onTap: () => go(_idxDocuments),
          children: [
            NavChild(
              label: 'Mes baux',
              selected: _navIndex == _idxDocuments && _docSub == 0,
              onTap: () => goDoc(0),
            ),
            NavChild(
              label: 'Garants',
              selected: _navIndex == _idxDocuments && _docSub == 1,
              onTap: () => goDoc(1),
            ),
            NavChild(
              label: 'Contrats archivés',
              selected: _navIndex == _idxDocuments && _docSub == 2,
              onTap: () => goDoc(2),
            ),
            NavChild(
              label: 'Mon dossier',
              selected: _navIndex == _idxDocuments && _docSub == 3,
              onTap: () => goDoc(3),
            ),
          ],
        ),
        NavEntry(
          icon: Icons.person_outline,
          label: 'Mon Profil',
          selected: _navIndex == _idxProfil,
          onTap: () => go(_idxProfil),
        ),
      ],
      footerBuilder: (ctx, extended) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SidebarActionButton(
            extended: extended,
            icon: Icons.home_outlined,
            label: 'Accueil',
            onTap: () {
              if (isNarrow) Navigator.of(ctx).pop();
              Navigator.of(ctx).pushNamedAndRemoveUntil('/', (r) => false);
            },
          ),
          SidebarActionButton(
            extended: extended,
            icon: Icons.logout,
            label: 'Se déconnecter',
            onTap: _doLogout,
            color: AppColors.error,
          ),
        ],
      ),
    );
  }

  void _openChambre(int id) => setState(() => _selectedChambreId = id);
  void _closeChambre() => setState(() => _selectedChambreId = null);

  /// Depuis une annonce déjà contactée : ferme la fiche, bascule sur
  /// « Mes discussions » et ouvre le fil demandé (avec tout son historique).
  void _openDiscussion(int demandeId) {
    setState(() {
      _selectedChambreId = null;
      _navIndex = _idxMessages;
      _openDemandeId = demandeId;
    });
  }

  Widget _buildBody() {
    if (_selectedChambreId != null) {
      return ChambreDetailView(
        chambreId: _selectedChambreId!,
        onBack: _closeChambre,
        onOuvrirDiscussion: _openDiscussion,
      );
    }

    if (_error != null) {
      return AppErrorState(
        error: _error!,
        onRetry: () {
          setState(() => _error = null);
          _refresh();
        },
      );
    }
    final bundle = _data;
    if (bundle == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return switch (_navIndex) {
      _idxDashboard => _DashboardSection(
        bundle: bundle,
        pendingEdls: _pendingEdls,
        pendingBails: _pendingBails,
        unreadNotifs: _unreadNotifs,
        allNotifs: _allNotifs,
        garantRequired: _garantRequired,
        hasSignature: _hasSignature,
        hasGarant: _hasGarant,
        onVoirChambres: _goToChambres,
        onVoirEdl: _goToEdl,
        onVoirBaux: _goToBaux,
        onNotifTap: _onNotifTap,
        onMarkAllNotifsRead: _markAllNotifsRead,
        onVoirGarants: _goToGarants,
        onCompleterProfil: _goToProfil,
        onCreerSignature: _createSignature,
        onParcoursAction: _onParcoursAction,
        hasIdentityDoc: _hasIdentityDoc,
        onVoirDossier: _goToDossier,
      ),
      _idxChambres => _ChambresSection(
        chambres: bundle.available,
        onTap: _openChambre,
      ),
      _idxProfil => _ProfilSection(
        profile: bundle.profile,
        // Recharge le profil du parent : « Entrer en contact » et l'aperçu de
        // « Ma fiche de profil » lisent la même fiche.
        onChanged: _refresh,
      ),
      _idxEdl => _InteractionsSection(
        key: ValueKey('edl$_edlSub'),
        initialTab: _edlSub,
        showTabBar: false,
        onEdlChanged: _onEdlChanged,
      ),
      _idxMessages => _MesDiscussionsTab(
        initialDemandeId: _openDemandeId,
        onInitialDemandeConsumed: () => _openDemandeId = null,
        onVoirAnnonce: _openChambre,
        resetToListToken: _messagesResetToken,
      ),
      _idxDocuments => _DocumentsSection(
        key: ValueKey('doc$_docSub'),
        initialTab: _docSub,
        showTabBar: false,
      ),
      _idxFinances => const _FinancesSection(),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 800;
    final sidebar = _buildSidebar(isNarrow: isNarrow);
    final body = _buildBody();

    return Scaffold(
      key: _scaffoldKey,
      drawer: isNarrow ? sidebar : null,
      appBar: isNarrow
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.menu),
                tooltip: 'Ouvrir le menu',
                onPressed: () {
                  if (!_navCtrl.extended) _navCtrl.setExtended(true);
                  _scaffoldKey.currentState?.openDrawer();
                },
              ),
              // Titre = section courante (et non un « Mon Espace » fixe qui ne
              // disait pas où l'on est). Le bouton menu (leading) est inchangé.
              title: Text(locataireNavTitle(_navIndex, docSub: _docSub, edlSub: _edlSub)),
            )
          : null,
      body: Row(
        children: [
          if (!isNarrow) sidebar,
          Expanded(
            child: KeyedSubtree(key: _contentKey, child: body),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Titre de l'`AppBar` mobile du locataire = section courante (pur, testé).
/// [docSub]/[edlSub] : sous-menu actif de « Documents » / « État des lieux ».
@visibleForTesting
String locataireNavTitle(int navIndex, {int docSub = 0, int edlSub = 0}) {
  const edl = ['Vision générale', 'Entrée', 'Sortie'];
  return switch (navIndex) {
    0 => 'Rechercher location',
    1 => 'Tableau de bord',
    2 => 'État des lieux · ${edl[edlSub.clamp(0, edl.length - 1)]}',
    3 => 'Mes discussions',
    4 => _kDocumentsSubsections[docSub.clamp(0, _kDocumentsSubsections.length - 1)],
    5 => 'Mes Finances',
    6 => 'Mon Profil',
    _ => 'HabitaFrance',
  };
}

class _LocBundle {
  final List<ChambreModel> available;
  final int total;
  final UsersClient? profile;

  _LocBundle({
    required this.available,
    required this.total,
    required this.profile,
  });
}

// ─────────────────────────────────────────────────────────────────────────────

/// Barre de titre standard des pages du locataire (même style que « Mon Profil »).
/// [title] = nom de la page. Hauteur constante pour rester identique sur toutes
/// les pages (les actions d'édition vivent dans l'en-tête de leur section).
class _LocataireSectionBar extends StatelessWidget {
  final String title;
  const _LocataireSectionBar({required this.title});

  @override
  Widget build(BuildContext context) {
    // Barre standard du système (fond distinct + ombre en bas via le thème).
    return AppTopBar(title: title);
  }
}

/// Tableau de bord du locataire — **lecture seule** : n'affiche que ce qui est
/// en attente (EDL à signer, messages non lus) et sert de raccourcis vers les
/// menus correspondants. L'utilisateur n'y modifie rien.
class _DashboardSection extends StatelessWidget {
  final _LocBundle bundle;
  final List<EtatDesLieuxModel> pendingEdls;
  final List<EtatDesLieuxModel> pendingBails;
  final List<NotificationModel> unreadNotifs;

  /// Lues + non lues : alimente le bloc « Notifications » et son historique.
  final List<NotificationModel> allNotifs;
  final bool garantRequired;
  final bool hasSignature;
  final bool hasGarant;
  final VoidCallback onVoirChambres;
  final VoidCallback onVoirEdl;

  /// Ouvre Documents › Mes baux (là où le locataire signe son bail).
  final VoidCallback onVoirBaux;
  final ValueChanged<NotificationModel> onNotifTap;
  final VoidCallback onMarkAllNotifsRead;
  final VoidCallback onVoirGarants;
  final VoidCallback onCompleterProfil;
  final VoidCallback onCreerSignature;

  /// Action d'une étape du parcours (frise « du contact au bail »).
  final ValueChanged<ParcoursAction> onParcoursAction;

  /// Pièce d'identité présente dans « Mon dossier » ? `null` = inconnu.
  final bool? hasIdentityDoc;

  /// Ouvre Documents › Mon dossier.
  final VoidCallback onVoirDossier;

  const _DashboardSection({
    required this.bundle,
    required this.pendingEdls,
    required this.pendingBails,
    required this.unreadNotifs,
    this.allNotifs = const [],
    required this.garantRequired,
    required this.hasSignature,
    required this.hasGarant,
    required this.onVoirChambres,
    required this.onVoirEdl,
    required this.onVoirBaux,
    required this.onNotifTap,
    required this.onMarkAllNotifsRead,
    required this.onVoirGarants,
    required this.onCompleterProfil,
    required this.onCreerSignature,
    required this.onParcoursAction,
    this.hasIdentityDoc,
    required this.onVoirDossier,
  });

  /// Construit les conditions « prêt à louer » du locataire.
  List<ChecklistItem> _checklistItems() {
    final p = bundle.profile;
    final profilComplet =
        (p?.fullName?.trim().isNotEmpty ?? false) &&
        (p?.phone?.trim().isNotEmpty ?? false) &&
        p?.dateOfBirth != null;
    return [
      ChecklistItem(
        label: 'Compléter mon profil',
        hint: 'Nom, téléphone et date de naissance',
        done: profilComplet,
        actionLabel: 'Compléter',
        ctaLabel: 'Compléter mon profil',
        onAction: onCompleterProfil,
      ),
      // Le bail doit identifier les parties, adresse comprise : obligatoire.
      ChecklistItem(
        label: 'Renseigner mon adresse',
        hint: 'Obligatoire pour louer : elle figure dans le bail',
        done: p?.hasAdresse ?? false,
        actionLabel: 'Renseigner',
        ctaLabel: 'Renseigner mon adresse',
        onAction: onCompleterProfil,
      ),
      ChecklistItem(
        label: 'Enregistrer ma signature électronique',
        hint: 'Nécessaire pour signer vos états des lieux et baux',
        done: hasSignature,
        actionLabel: 'Créer ma signature',
        ctaLabel: 'Créer ma signature',
        onAction: onCreerSignature,
      ),
      // Un garant n'est demandé que si le bail du locataire est « avec
      // garant » : pour un bail « sans garant », l'item n'existe pas (il
      // resterait sinon décoché et bloquerait « Tout est prêt »).
      if (garantRequired)
        ChecklistItem(
          label: 'Enregistrer un garant (caution)',
          hint: 'Exigé par votre bail (« avec garant »)',
          done: hasGarant,
          actionLabel: 'Ajouter un garant',
          ctaLabel: 'Ajouter un garant',
          onAction: onVoirGarants,
        ),
      // Les pièces du dossier servent à candidater : recommandé, JAMAIS
      // bloquant (on peut candidater sans dossier). Caché si l'état est inconnu.
      if (hasIdentityDoc != null)
        ChecklistItem(
          label: 'Documents du dossier (au moins une pièce d\'identité)',
          hint: 'Déposés une fois dans « Mon dossier », réutilisables pour '
              'chaque candidature',
          done: hasIdentityDoc!,
          optional: true,
          actionLabel: 'Ajouter mes documents',
          ctaLabel: 'Ajouter mes documents',
          onAction: onVoirDossier,
        ),
    ];
  }

  static final _dateFmt = DateFormat('dd/MM/yyyy');

  @override
  Widget build(BuildContext context) {
    final profile = bundle.profile;
    final rawName = profile?.fullName?.trim() ?? '';
    final firstName = rawName.isNotEmpty ? rawName.split(' ').first : '';
    final greeting = firstName.isNotEmpty
        ? 'Bonjour, $firstName !'
        : 'Bienvenue !';
    // Tâches RÉELLES : EDL/bail à signer + éléments obligatoires manquants de
    // la checklist + notifications non lues. « À jour » seulement si rien.
    final checklist = _checklistItems();
    // Seuls les éléments OBLIGATOIRES comptent (les documents du dossier sont
    // facultatifs : ils n'empêchent ni « à jour » ni la candidature).
    final missing = missingRequired(checklist);
    final summary = summarizeDashboard(
      edlToSign: pendingEdls.length,
      bailToSign: pendingBails.length,
      missingDossier: missing.length,
      unreadNotifs: unreadNotifs.length,
      dossierCtaLabel: missing.isEmpty
          ? 'Compléter mon profil'
          : (missing.first.ctaLabel ?? missing.first.label),
    );
    final aJour = summary.upToDate;
    final VoidCallback ctaAction = switch (summary.cta) {
      DashboardCta.signEdl || DashboardCta.signBail => onVoirEdl,
      DashboardCta.completeDossier => missing.first.onAction ?? onCompleterProfil,
      DashboardCta.search => onVoirChambres,
    };
    final ctaIcon = switch (summary.cta) {
      DashboardCta.signEdl || DashboardCta.signBail => Icons.draw_outlined,
      DashboardCta.completeDossier => Icons.checklist_rtl,
      DashboardCta.search => Icons.search,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _LocataireSectionBar(title: 'Tableau de bord'),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Carte d'accueil ────────────────────────────────────
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      decoration: BoxDecoration(
                        color: AppColors.primaryFixed,
                        borderRadius: AppRadius.borderLg,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.20),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, cardCns) {
                          // En dessous de ~400px de large (mobile portrait),
                          // le texte + bouton + icône de 72px sur une même
                          // ligne débordaient (le bouton « Rechercher une
                          // location » n'a pas la place de tenir à côté de
                          // l'icône) : on empile icône puis texte/bouton.
                          final narrow = cardCns.maxWidth < 400;
                          final greetingCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                greeting,
                                style: AppTypography.headlineMd.copyWith(
                                  color: AppColors.onPrimaryFixedVariant,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                summary.title,
                                style: AppTypography.titleLg.copyWith(
                                  color: AppColors.onPrimaryFixedVariant,
                                ),
                              ),
                              if (summary.detail.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  summary.detail,
                                  style: AppTypography.bodyMd.copyWith(
                                    color: AppColors.onPrimaryFixedVariant
                                        .withValues(alpha: 0.75),
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.lg),
                              SizedBox(
                                width: narrow ? double.infinity : null,
                                child: FilledButton.icon(
                                  onPressed: ctaAction,
                                  icon: Icon(ctaIcon, size: 16),
                                  label: Text(summary.ctaLabel),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: AppColors.onPrimary,
                                  ),
                                ),
                              ),
                            ],
                          );
                          final icon = Icon(
                            aJour
                                ? Icons.check_circle_outline
                                : Icons.notifications_active_outlined,
                            size: narrow ? 36 : 72,
                            color: AppColors.primary,
                          );
                          if (narrow) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                icon,
                                const SizedBox(height: AppSpacing.sm),
                                greetingCol,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: greetingCol),
                              const SizedBox(width: AppSpacing.lg),
                              icon,
                            ],
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: AppSpacing.xl),

                    // ── Mon parcours + Prochaines étapes (bail signé) ──────
                    // `bundle` est recréé à chaque rafraîchissement : la clé
                    // force la section (auto-chargeante) à se recharger.
                    LocataireParcoursSection(
                      key: ValueKey(identityHashCode(bundle)),
                      onAction: onParcoursAction,
                    ),

                    // ── Conditions pour louer (checklist + liens) ─────────
                    ReadinessChecklist(items: checklist),
                    const SizedBox(height: AppSpacing.xl),

                    // « Vous êtes à jour ✓ » est déjà dit par la carte d'accueil
                    // ci-dessus : pas de second bloc qui répète le même titre.
                    if (!aJour) ...[
                      // ── États des lieux à signer ──────────────────────────
                      if (pendingEdls.isNotEmpty) ...[
                        _sectionHeader(
                          icon: Icons.assignment_outlined,
                          title: 'États des lieux à signer',
                          actionLabel: 'Voir tout',
                          onAction: onVoirEdl,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ...pendingEdls.map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: _DashboardEdlTile(
                              edl: e,
                              dateFmt: _dateFmt,
                              onTap: onVoirEdl,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],

                      // ── Baux à signer (document distinct de l'EDL) ────────
                      if (pendingBails.isNotEmpty) ...[
                        _sectionHeader(
                          icon: Icons.description_outlined,
                          title: 'Baux à signer',
                          actionLabel: 'Voir tout',
                          onAction: onVoirBaux,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ...pendingBails.map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: _DashboardEdlTile(
                              edl: e,
                              dateFmt: _dateFmt,
                              onTap: onVoirBaux,
                              bail: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ],

                    // ── Notifications (non lues + historique des lues) ───────
                    // Hors du bloc « à jour / en attente » : même sans rien de
                    // nouveau, les notifications lues restent consultables.
                    if (allNotifs.isNotEmpty || unreadNotifs.isNotEmpty) ...[
                      NotificationsPanel(
                        notifications: allNotifs.isNotEmpty
                            ? allNotifs
                            : unreadNotifs,
                        onTap: onNotifTap,
                        onMarkAllRead: onMarkAllNotifsRead,
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],

                    // ── Aide : le manuel, sans le chercher dans le menu ─────
                    const LocataireHelpCard(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader({
    required IconData icon,
    required String title,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(title, style: AppTypography.titleLg)),
        TextButton.icon(
          onPressed: onAction,
          label: Text(actionLabel),
          icon: const Icon(Icons.arrow_forward, size: 16),
          iconAlignment: IconAlignment.end,
        ),
      ],
    );
  }
}

/// Tuile compacte (lecture seule) d'un EDL à signer affichée dans le tableau de
/// bord ; ouvre le menu « État des lieux ».
class _DashboardEdlTile extends StatelessWidget {
  final EtatDesLieuxModel edl;
  final DateFormat dateFmt;
  final VoidCallback onTap;

  /// Carte « Bail à signer » : l'échéance affichée est le début du bail (pas la
  /// date de l'EDL) + la mention « le bailleur a déjà signé » quand c'est vrai.
  final bool bail;

  const _DashboardEdlTile({
    required this.edl,
    required this.dateFmt,
    required this.onTap,
    this.bail = false,
  });

  @override
  Widget build(BuildContext context) {
    final lieu = [
      edl.immeubleNom,
      edl.chambreNom,
    ].where((s) => s != null && s.isNotEmpty).join(' · ');
    final bailleur = (edl.bailleurNom?.trim().isNotEmpty ?? false)
        ? edl.bailleurNom
        : edl.proprietaireNom;
    final dateStr = bail
        ? bailToSignSubtitle(
            dateDebutBail: edl.dateDebutBail,
            bailleurNom: bailleur,
            bailleurSigned: edl.bailSignedBy('proprietaire'),
          )
        : (edl.dateFinalisation != null
              ? 'Finalisé le ${dateFmt.format(edl.dateFinalisation!)}'
              : 'Finalisé');
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.borderMd,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          // Signer un document est une tâche courante, pas une alerte : accent
          // d'action (primary), le rouge est réservé au danger/retard.
          color: AppColors.primary.withValues(alpha: 0.06),
          borderRadius: AppRadius.borderMd,
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.30)),
        ),
        child: Row(
          children: [
            Icon(Icons.draw_outlined, size: 20, color: AppColors.primary),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lieu.isEmpty ? 'État des lieux' : lieu,
                    style: AppTypography.bodyMd.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    bail ? dateStr : '${edl.typeLabel} · $dateStr',
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.chevron_right, color: AppColors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// « Mes discussions » du locataire — **exactement le même écran que
/// « Messages » du propriétaire** ([MessagerieView]), monté avec la
/// configuration de rôle locataire : liste + fiche de profil + fil, barre de
/// titre permanente, recherche seulement à la racine.
///
/// Toute la logique de messagerie est mutualisée : ce widget ne fait que
/// brancher le rôle et les entrées propres à l'espace locataire (ouverture
/// directe d'un fil depuis une annonce, affichage de l'annonce dans le cadre).
class _MesDiscussionsTab extends StatelessWidget {
  /// Fil à ouvrir d'emblée (clic « Discuter avec le propriétaire » sur une
  /// annonce déjà contactée).
  final int? initialDemandeId;
  final VoidCallback? onInitialDemandeConsumed;
  final void Function(int chambreId)? onVoirAnnonce;
  final int resetToListToken;

  const _MesDiscussionsTab({
    this.initialDemandeId,
    this.onInitialDemandeConsumed,
    this.onVoirAnnonce,
    this.resetToListToken = 0,
  });

  @override
  Widget build(BuildContext context) => MessagerieView(
    role: MessagerieRole.locataire,
    title: 'Mes discussions',
    initialDemandeId: initialDemandeId,
    onInitialDemandeConsumed: onInitialDemandeConsumed,
    onVoirAnnonce: onVoirAnnonce,
    resetToListToken: resetToListToken,
  );
}

// ─────────────────────────────────────────────────────────────────────────────

class _ChambresSection extends StatefulWidget {
  final List<ChambreModel> chambres;
  final void Function(int id) onTap;

  const _ChambresSection({required this.chambres, required this.onTap});

  @override
  State<_ChambresSection> createState() => _ChambresSectionState();
}

class _ChambresSectionState extends State<_ChambresSection> {
  String _query = '';
  ChambreFilter _filter = ChambreFilter.empty;

  /// Résultats sur une carte plutôt qu'en grille. Mode d'affichage, pas
  /// filtre : `_filtered` reste la source des deux vues.
  bool _mapMode = false;

  /// Points d'intérêt superposés sur la carte (« Filtres carte »).
  Set<MapPoiCategory> _poiCategories = const {};

  /// Équipements « dans l'annonce » par chambre (carte + filtre).
  Map<int, List<String>> _equip = const {};

  /// Disponibilité (+ date de libération connue) par chambre (carte + filtre).
  Map<int, ChambreDisponibiliteModel> _dispo = const {};

  @override
  void initState() {
    super.initState();
    _loadExtras();
  }

  @override
  void didUpdateWidget(_ChambresSection old) {
    super.didUpdateWidget(old);
    if (old.chambres.map((c) => c.id).toSet() !=
        widget.chambres.map((c) => c.id).toSet()) {
      _loadExtras();
    }
  }

  Future<void> _loadExtras() async {
    final ids = widget.chambres.map((c) => c.id).toList();
    final results = await Future.wait([
      InventaireDatasource.annonceLabelsByChambre(ids),
      ChambresDatasource.disponibiliteByIds(ids),
    ]);
    if (!mounted) return;
    setState(() {
      _equip = results[0] as Map<int, List<String>>;
      _dispo = results[1] as Map<int, ChambreDisponibiliteModel>;
    });
  }

  List<ChambreModel> get _filtered {
    return widget.chambres.where((c) {
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        final inName = c.roomName.toLowerCase().contains(q);
        final inImm = c.immeubleName?.toLowerCase().contains(q) ?? false;
        final inAddr = c.immeubleAddress?.toLowerCase().contains(q) ?? false;
        final inCity = c.immeubleCity?.toLowerCase().contains(q) ?? false;
        if (!inName && !inImm && !inAddr && !inCity) return false;
      }
      final f = _filter;
      final dispo = _dispo[c.id];
      if (f.masquerLouees && dispo != null && !dispo.disponible) return false;
      if (f.disponibleAPartirDe != null) {
        if (dispo == null || !dispo.disponibleAvant(f.disponibleAPartirDe!)) {
          return false;
        }
      }
      if (f.equipements.isNotEmpty) {
        final labels = _equip[c.id] ?? const [];
        if (!f.equipements.every(labels.contains)) return false;
      }
      if (f.city.isNotEmpty &&
          !(c.immeubleCity?.toLowerCase().contains(f.city.toLowerCase()) ??
              false)) {
        return false;
      }
      if (f.region.isNotEmpty &&
          !(c.immeubleRegion?.toLowerCase().contains(f.region.toLowerCase()) ??
              false)) {
        return false;
      }
      if (f.department.isNotEmpty &&
          !(c.immeubleDepartment?.toLowerCase().contains(
                f.department.toLowerCase(),
              ) ??
              false)) {
        return false;
      }
      if (f.bailType == BailTypeFilter.collectif && !c.immeubleBailLocation) {
        return false;
      }
      if (f.bailType == BailTypeFilter.individuel &&
          !c.immeubleBailIndividuel) {
        return false;
      }
      if (f.m2Min != null && (c.m2 == null || c.m2! < f.m2Min!)) {
        return false;
      }
      if (f.m2Max != null && (c.m2 == null || c.m2! > f.m2Max!)) {
        return false;
      }
      if (f.prixMin != null &&
          (c.prixLoyer == null || c.prixLoyer! < f.prixMin!)) {
        return false;
      }
      if (f.prixMax != null &&
          (c.prixLoyer == null || c.prixLoyer! > f.prixMax!)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// « 3 chambres — 1 disponible » : les chambres louées restent listées
  /// (avec leur date de libération), donc le total n'est PAS le nombre de
  /// chambres libres. Même règle de disponibilité que la fiche immeuble
  /// ([chambreEstDisponible]) — avant, « 3 chambres disponibles » s'affichait
  /// au-dessus de trois chambres louées.
  String _compteurChambres(List<ChambreModel> chambres) {
    final total = chambres.length;
    final libres = chambres
        .where((c) => chambreEstDisponible(_dispo[c.id], c))
        .length;
    final suffixe = libres == 0
        ? 'aucune disponible'
        : '$libres disponible${libres > 1 ? 's' : ''}';
    return '$total chambre${total > 1 ? 's' : ''} — $suffixe';
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _LocataireSectionBar(title: 'Chambres à louer'),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Barre de recherche
                    Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLowest,
                        borderRadius: AppRadius.borderFull,
                        border: Border.all(color: AppColors.outlineVariant),
                      ),
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: 'Rechercher une chambre, immeuble, ville…',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: AppSpacing.md,
                          ),
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  tooltip: 'Effacer la recherche',
                                  onPressed: () => setState(() => _query = ''),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    FilterPanel(
                      filter: _filter,
                      onChanged: (f) => setState(() => _filter = f),
                      modules: const {
                        FilterModule.localisation,
                        FilterModule.bail,
                        FilterModule.meuble,
                        FilterModule.typeImmeuble,
                        FilterModule.surface,
                        FilterModule.prix,
                        FilterModule.equipements,
                        FilterModule.disponibilite,
                      },
                      trailingAtStart: true,
                      trailing: Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.sm),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MapModeToggle(
                              selected: _mapMode,
                              onTap: () =>
                                  setState(() => _mapMode = !_mapMode),
                            ),
                            if (_mapMode) ...[
                              const SizedBox(width: AppSpacing.sm),
                              MapPoiFilterButton(
                                selected: _poiCategories,
                                onChanged: (c) =>
                                    setState(() => _poiCategories = c),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    Text(
                      filtered.isEmpty
                          ? 'Aucune chambre ne correspond à la recherche.'
                          : _compteurChambres(filtered),
                      style: AppTypography.bodyMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    if (widget.chambres.isEmpty)
                      Center(
                        child: Column(
                          children: [
                            const SizedBox(height: AppSpacing.xl),
                            Icon(
                              Icons.bed_outlined,
                              size: 64,
                              color: AppColors.outline,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'Revenez bientôt — de nouvelles chambres\nseront disponibles prochainement.',
                              style: AppTypography.bodyMd.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else if (filtered.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xl),
                          child: Text(
                            'Aucun résultat pour « $_query »',
                            style: AppTypography.bodyMd.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else if (_mapMode)
                      // Hauteur bornée : la section est dans un
                      // `SingleChildScrollView`, où une carte « à hauteur
                      // libre » n'a pas de contrainte et lève une assertion.
                      // On lui donne une part de la fenêtre, plancher 440 px :
                      // en dessous, la fiche d'un bien (≈ 350 px + épingle),
                      // qui s'ouvre AU-DESSUS du marqueur, ne tient pas dans
                      // le cadre et sa photo/pastille de date sortent par le
                      // haut. La section défile, donc une carte un peu plus
                      // haute que la fenêtre reste atteignable.
                      SizedBox(
                        height: (MediaQuery.sizeOf(context).height * 0.62)
                            .clamp(440.0, 820.0),
                        child: ListingsMapView(
                          items: [
                            for (final c in filtered)
                              ChambreListing(c, disponibilite: _dispo[c.id]),
                          ],
                          filter: _filter,
                          searchQuery: _query,
                          activePoiCategories: _poiCategories,
                          onTapChambre: widget.onTap,
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth > 700 ? 3 : 2;
                          return GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: AppSpacing.md,
                                  mainAxisSpacing: AppSpacing.md,
                                  childAspectRatio: 0.64,
                                ),
                            itemCount: filtered.length,
                            itemBuilder: (context, i) => ChambreCard(
                              chambre: filtered[i],
                              equipementLabels:
                                  _equip[filtered[i].id] ?? const [],
                              disponibilite: _dispo[filtered[i].id],
                              onTap: () => widget.onTap(filtered[i].id),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ProfilSection extends StatefulWidget {
  final UsersClient? profile;

  /// Un enregistrement (infos, adresse, visibilité) a réussi : le parent
  /// recharge le profil.
  final VoidCallback? onChanged;

  const _ProfilSection({required this.profile, this.onChanged});

  @override
  State<_ProfilSection> createState() => _ProfilSectionState();
}

class _ProfilSectionState extends State<_ProfilSection> {
  bool _isEditing = false;
  bool _isSaving = false;
  bool _isDeleting = false;
  late Future<bool> _hasContratsFuture;

  late final TextEditingController _nameCtrl;

  // Valores exibidos (confirmados após salvar)
  late String _displayName;
  late String _displayPhone;
  DateTime? _displayDob;

  GlobalKey<FormBuilderState> _phoneFormKey = GlobalKey<FormBuilderState>();

  // Valores temporários durante edição
  DateTime? _editDob;

  static final _dateFmt = DateFormat('dd/MM/yyyy');

  static int _computeAge(DateTime dob) {
    final now = DateTime.now();
    int age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  @override
  void initState() {
    super.initState();
    _displayName = widget.profile?.fullName ?? '';
    _displayPhone = widget.profile?.phone ?? '';
    _displayDob = widget.profile?.dateOfBirth;
    _nameCtrl = TextEditingController(text: _displayName);
    _hasContratsFuture = EtatDesLieuxDatasource.hasContratsLocataire(
      AuthService.currentUser?.id ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleEdit() async {
    if (_isEditing) {
      // Annuler avec des saisies non enregistrées : on demande avant de jeter.
      final choice = await askBeforeLeavingProfileEdit(
        context,
        dirty: profileEditIsDirty(
          name: _nameCtrl.text,
          savedName: _displayName,
          phone: PhoneField.fullNumberFromState(
              _phoneFormKey.currentState, 'phone'),
          savedPhone: _displayPhone,
          dob: _editDob,
          savedDob: _displayDob,
        ),
      );
      if (!mounted || choice == UnsavedChoice.cancel) return;
      if (choice == UnsavedChoice.save) {
        await _save(); // en cas d'échec, on reste en édition (saisies gardées)
        return;
      }
      _nameCtrl.text = _displayName;
      setState(() {
        _editDob = _displayDob;
        _isEditing = false;
        _phoneFormKey = GlobalKey<FormBuilderState>();
      });
    } else {
      setState(() {
        _editDob = _displayDob;
        _isEditing = true;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    // Date de naissance : sans raccourcis « Demain / Dans 7 j » (sans sens).
    final picked = await showAppBirthDatePicker(
      context,
      initial: _editDob,
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year - 16, now.month, now.day),
    );
    if (picked != null && mounted) {
      setState(() => _editDob = picked);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer mon compte'),
        content: const Text(
          'Cette action est irréversible. Toutes vos données personnelles '
          'seront définitivement supprimées.\n\n'
          'Êtes-vous sûr de vouloir continuer ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: AppTheme.deleteButtonStyle,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer définitivement'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      await AuthService.deleteAccount();
      if (!mounted) return;
      await AuthService.signOut();
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userMessage(e))));
    }
  }

  Future<void> _save() async {
    final newName = _nameCtrl.text.trim();
    final newPhone =
        PhoneField.fullNumberFromState(_phoneFormKey.currentState, 'phone') ??
        '';
    final newDob = _editDob;
    setState(() => _isSaving = true);
    try {
      await AuthService.updateProfile(
        fullName: newName,
        phone: newPhone.isEmpty ? null : newPhone,
        age: newDob != null ? _computeAge(newDob) : null,
        dateOfBirth: newDob,
      );
      if (!mounted) return;
      setState(() {
        _displayName = newName;
        _displayPhone = newPhone;
        _displayDob = newDob;
        _isEditing = false;
        _isSaving = false;
        _phoneFormKey = GlobalKey<FormBuilderState>();
      });
      widget.onChanged?.call();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profil mis à jour')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      // Un doublon de téléphone remonte en 23505 : le traduire plutôt que
      // d'afficher « duplicate key value violates unique constraint… ».
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(authErrorMessage(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.profile?.email ?? AuthService.currentUser?.email ?? '';
    final createdAt = widget.profile?.createdAt;
    final initial = (_displayName.isNotEmpty ? _displayName : email)
        .substring(0, 1)
        .toUpperCase();
    final currentDob = _isEditing ? _editDob : _displayDob;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Barre de titre ──────────────────────────────────────────────
        const _LocataireSectionBar(title: 'Mon Profil'),

        // ── Corps ────────────────────────────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Mes informations ──────────────────────────────────
                    ProfileSectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // « Modifier » dans l'en-tête de LA SECTION qu'il
                          // édite (comme « Mon adresse »), avec un libellé :
                          // le crayon seul de la barre ne se lisait pas.
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: AppSpacing.md,
                            runSpacing: AppSpacing.sm,
                            children: [
                              Text(
                                'Mes informations',
                                style: AppTypography.titleLg,
                              ),
                              if (!_isEditing)
                                AppButton.edit(
                                  key: const ValueKey('profil-modifier'),
                                  label: 'Modifier',
                                  size: AppButtonSize.compact,
                                  onPressed: _toggleEdit,
                                )
                              else
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  children: [
                                    AppButton.cancel(
                                      key: const ValueKey('profil-annuler'),
                                      label: 'Annuler',
                                      size: AppButtonSize.compact,
                                      onPressed: _isSaving ? null : _toggleEdit,
                                    ),
                                    AppButton.save(
                                      key: const ValueKey('profil-enregistrer'),
                                      label: 'Enregistrer',
                                      size: AppButtonSize.compact,
                                      isBusy: _isSaving,
                                      onPressed: _isSaving ? null : _save,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          // Avatar
                          Center(
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                CircleAvatar(
                                  radius: 44,
                                  backgroundColor: AppColors.primaryFixed,
                                  child: Text(
                                    initial,
                                    style: AppTypography.headlineMd.copyWith(
                                      color: AppColors.onPrimaryFixedVariant,
                                    ),
                                  ),
                                ),
                                if (_isEditing)
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.surfaceContainerLowest,
                                        width: 2,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.edit,
                                      size: 14,
                                      color: AppColors.onPrimary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xl),

                          // ── Nom complet ──────────────────────────────────────
                          _fieldLabel('NOM COMPLET'),
                          // Lecture : même champ statique que e-mail/téléphone (un
                          // TextField désactivé paraissait un placeholder grisé).
                          if (_isEditing)
                            TextField(
                              controller: _nameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                hintText: 'Jean Dupont',
                              ),
                            )
                          else
                            _staticField(
                              _nameCtrl.text.trim().isEmpty
                                  ? '—'
                                  : _nameCtrl.text,
                            ),
                          const SizedBox(height: AppSpacing.lg),

                          // ── E-mail ───────────────────────────────────────────
                          _fieldLabel('E-MAIL'),
                          _staticField(email),
                          const SizedBox(height: AppSpacing.lg),

                          // ── Téléphone ────────────────────────────────────────
                          _fieldLabel('TÉLÉPHONE'),
                          if (_isEditing)
                            FormBuilder(
                              key: _phoneFormKey,
                              child: PhoneField(
                                name: 'phone',
                                initialValue: _displayPhone,
                              ),
                            )
                          else
                            _staticField(
                              _displayPhone.isEmpty ? '—' : _displayPhone,
                            ),
                          // Téléphone vide (ex. écarté à la confirmation d'e-mail
                          // car déjà utilisé) : on suggère de le renseigner.
                          if (!_isEditing)
                            PhoneMissingHint(
                              phone: _displayPhone,
                              onAdd: () => setState(() => _isEditing = true),
                            ),
                          const SizedBox(height: AppSpacing.lg),

                          // ── Date de naissance ────────────────────────────────
                          _fieldLabel('DATE DE NAISSANCE'),
                          InkWell(
                            onTap: _isEditing ? _pickDate : null,
                            borderRadius: AppRadius.borderSm,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: _isEditing
                                    ? AppColors.surfaceContainerLowest
                                    : AppColors.surfaceContainerLow,
                                borderRadius: AppRadius.borderSm,
                                border: Border.all(
                                  color: _isEditing
                                      ? AppColors.primary
                                      : AppColors.outlineVariant,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      currentDob != null
                                          ? _dateFmt.format(currentDob)
                                          : _isEditing
                                          ? 'Sélectionner une date'
                                          : 'Non renseignée',
                                      style: AppTypography.bodyMd.copyWith(
                                        color: currentDob == null
                                            ? AppColors.onSurfaceVariant
                                                  .withValues(alpha: 0.5)
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (_isEditing)
                                    Icon(
                                      Icons.calendar_today_outlined,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (currentDob != null) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Text(
                                'Âge : ${_computeAge(currentDob)} ans',
                                style: AppTypography.bodyMd.copyWith(
                                  color: AppColors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.lg),

                          // ── Type de compte ───────────────────────────────────
                          _fieldLabel('TYPE DE COMPTE'),
                          _staticField('Locataire'),

                          // ── Membre depuis ────────────────────────────────────
                          if (createdAt != null) ...[
                            const SizedBox(height: AppSpacing.lg),
                            _fieldLabel('MEMBRE DEPUIS'),
                            _staticField(_dateFmt.format(createdAt)),
                          ],

                          const SizedBox(height: AppSpacing.lg),
                          // ── Info ─────────────────────────────────────────────
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: AppRadius.borderMd,
                              border: Border.all(
                                color: AppColors.outlineVariant,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: AppColors.onSurfaceVariant,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    "Pour modifier votre adresse e-mail, "
                                    "contactez l'administrateur de la "
                                    "plateforme. Votre mot de passe se change "
                                    "plus bas, dans « Mot de passe ».",
                                    style: AppTypography.bodyMd.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mon adresse (imprimée dans le bail) ──────────────
                    ProfileSectionCard(
                      child: ProfileAddressSection(
                        profile: widget.profile,
                        isLocataire: true,
                        onSaved: widget.onChanged,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Ma fiche de profil (vue par les propriétaires) ───
                    ProfileSectionCard(
                      child: ProfileVisibilitySection(
                        profile: widget.profile,
                        audience: 'aux propriétaires que vous contactez',
                        onChanged: widget.onChanged,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mes moyens de paiement (comment je règle) ────────
                    const ProfileSectionCard(
                      child: PaymentMethodsSection(isLocataire: true),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Ma signature ──────────────────────────────────────
                    const ProfileSectionCard(
                      child: _LocataireSignatureSection(),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mot de passe ──────────────────────────────────────
                    const ProfileSectionCard(child: ChangePasswordSection()),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Apparence ─────────────────────────────────────────
                    const ProfileSectionCard(child: ThemePickerSection()),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Zone dangereuse ───────────────────────────────────
                    ProfileSectionCard(
                      child: _DangerZoneSection(
                        hasContratsFuture: _hasContratsFuture,
                        isDeleting: _isDeleting,
                        onDelete: _confirmDelete,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text,
      style: AppTypography.labelSm.copyWith(
        color: AppColors.onSurfaceVariant,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _staticField(String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: 14,
    ),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      borderRadius: AppRadius.borderSm,
      border: Border.all(color: AppColors.outlineVariant),
    ),
    child: Text(value, style: AppTypography.bodyMd),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Section État des lieux (onglet du locataire)

class _InteractionsSection extends StatefulWidget {
  final int initialTab;
  final bool showTabBar;

  /// Appelé quand un EDL/bail a changé (acceptation, signature du bail,
  /// fermeture d'une fiche) : le parent recharge le tableau de bord.
  final VoidCallback? onEdlChanged;
  const _InteractionsSection({
    super.key,
    this.initialTab = 0,
    this.showTabBar = true,
    this.onEdlChanged,
  });

  @override
  State<_InteractionsSection> createState() => _InteractionsSectionState();
}

class _InteractionsSectionState extends State<_InteractionsSection>
    with SingleTickerProviderStateMixin, RealtimeRefreshMixin {
  late final TabController _tabCtrl;
  late Future<List<EtatDesLieuxModel>> _future;

  /// Fiche d'EDL affichée **dans le cadre** de la page (pas une nouvelle route).
  /// Null = on montre la liste/onglets.
  Widget? _detailView;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab,
    );
    _future = _load();
  }

  /// Ouvre une fiche d'EDL en **plein cadre** (in-frame). [edl] détermine la page :
  /// collectif (parties communes) ou privatif individuel. La fermeture restaure la
  /// liste et recharge. Le mode locataire restreint déjà l'édition à ses propres
  /// observations (lecture seule une fois finalisé).
  ///
  /// [openReserves] : ouvre la fiche individuelle directement sur l'onglet
  /// « Réserves » (bouton « Faire une réserve »).
  Future<void> _openDetail(
    EtatDesLieuxModel edl, {
    bool openReserves = false,
  }) async {
    void close([bool _ = false]) {
      if (!mounted) return;
      setState(() {
        _detailView = null;
        _future = _load();
      });
      // La fiche a pu signer/accepter : le tableau de bord doit se recharger.
      widget.onEdlChanged?.call();
    }

    // Signale toute erreur de chargement : un clic ne doit jamais « ne rien
    // faire » en silence.
    void fail(Object? e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e == null
                ? 'Impossible d\'ouvrir cet état des lieux — données introuvables. '
                      'Réessayez.'
                : userMessage(e),
          ),
        ),
      );
    }

    if (edl.partie == PartieEdl.commune) {
      ImmeublesModel? imm;
      try {
        imm = await ImmeublesDatasource.byId(edl.immeubleId);
      } catch (e) {
        fail(e);
        return;
      }
      if (!mounted) return;
      if (imm == null) {
        fail(null);
        return;
      }
      setState(() {
        _detailView = EdlCollectifNonMeubleePage(
          immeuble: imm!,
          typeEdl: edl.typeEdl,
          existingEdl: edl,
          isLocataire: true,
          meublee: imm.locationMeuble == true,
          onClose: close,
        );
      });
      return;
    }
    if (edl.partie == PartieEdl.privative &&
        edl.typeBail == 'individuel' &&
        edl.chambreId != null) {
      ImmeublesModel? imm;
      ChambreModel? chambre;
      try {
        imm = await ImmeublesDatasource.byId(edl.immeubleId);
        final chambres = await ChambresDatasource.listByImmeubles([
          edl.immeubleId,
        ]);
        chambre = chambres.where((c) => c.id == edl.chambreId).firstOrNull;
      } catch (e) {
        fail(e);
        return;
      }
      if (!mounted) return;
      if (imm == null || chambre == null) {
        fail(null);
        return;
      }
      setState(() {
        _detailView = EdlIndividuelMeubleePage(
          immeuble: imm!,
          chambre: chambre!,
          typeEdl: edl.typeEdl,
          existingEdl: edl,
          isLocataire: true,
          meublee: imm.locationMeuble == true,
          initialTabIndex: openReserves ? kReservesTabIndex : 0,
          onClose: close,
        );
      });
      return;
    }
    // EDL privatif (single-room / legado) → vue détaillée, en plein cadre
    // (sidebar conservée), comme les autres fiches.
    setState(() {
      _detailView = _EdlDetailPage(
        edl: edl,
        onAccepter: () => _accepter(edl),
        onClose: close,
      );
    });
  }

  @override
  Set<String> get watchedEntities => {'edl'};

  @override
  void onRealtimeChange() {
    final f = _load();
    setState(() {
      _future = f;
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<List<EtatDesLieuxModel>> _load() {
    final uid = AuthService.currentUser?.id ?? '';
    // Inclui EDLs privatifs (locataire_id) + collectifs onde é preneur.
    return EtatDesLieuxDatasource.listForLocataire(uid);
  }

  Future<void> _accepter(EtatDesLieuxModel edl) async {
    // Vérifie/crée la signature, montre l'aperçu PDF avec bouton « Signer »,
    // puis enregistre l'acceptation.
    final sigUrl = await runLocataireSignatureFlow(context, edl);
    if (sigUrl == null || !mounted) return;
    try {
      await EtatDesLieuxDatasource.locataireAccepter(
        edl.id,
        locataireSignatureUrl: sigUrl,
      );
      // Vérifie que la signature est bien posée sur l'EDL.
      final ok = await EtatDesLieuxDatasource.isLocataireSigned(edl.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'État des lieux accepté et signé ✓'
                : 'Accepté, mais la signature n\'a pas pu être confirmée — '
                      'rouvrez le document pour vérifier.',
          ),
        ),
      );
      setState(() {
        _future = _load();
      });
      widget.onEdlChanged?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userMessage(e))));
    }
  }

  /// « Signer bail » depuis la liste : appose la signature du locataire sur le
  /// BAIL (colonnes bail_*, document distinct de l'EDL) via le flux partagé.
  Future<void> _signerBail(EtatDesLieuxModel edl) async {
    try {
      final signed = await runSignerBailFlow(
        context,
        edlId: edl.id,
        fallback: edl,
        role: 'locataire',
      );
      if (signed == null || !mounted) return;
      if (signed.bailSignedBy('locataire')) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Bail signé ✓')));
        setState(() {
          _future = _load();
        });
        widget.onEdlChanged?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    }
  }

  /// `true` se o EDL ainda está dentro da janela de **avenant** configurada na
  /// criação (snapshot `avenant_window_days`), e portanto comporta um avenant.
  static bool _isAvenantOpen(EtatDesLieuxModel edl) {
    if (edl.partie != PartieEdl.privative) return false;
    if (edl.chambreId == null) return false;
    if (edl.typeEdl != 'entree') return false;
    return edl.isAvenantWindowOpen;
  }

  /// « Faire une réserve » : ouvre la fiche individuelle **dans le cadre**
  /// (menu latéral conservé, comme [_openDetail]) directement sur l'onglet
  /// « Réserves ».
  Future<void> _openAddition(EtatDesLieuxModel edl) async {
    if (edl.chambreId == null) return;
    await _openDetail(edl, openReserves: true);
  }

  @override
  Widget build(BuildContext context) {
    // Fiche ouverte in-frame → on l'affiche à la place de la liste/onglets.
    if (_detailView != null) return _detailView!;
    const subLabels = ['Vision générale', 'Entrée', 'Sortie'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LocataireSectionBar(
          title: widget.showTabBar
              ? 'État des lieux'
              : subLabels[widget.initialTab.clamp(0, 2)],
        ),
        if (widget.showTabBar) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: AppTabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Vision générale'),
                Tab(text: 'Entrée'),
                Tab(text: 'Sortie'),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
        Expanded(
          child: FutureBuilder<List<EtatDesLieuxModel>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return AppErrorState(
                  error: snapshot.error!,
                  onRetry: onRealtimeChange,
                );
              }
              final all = snapshot.data ?? [];
              final pending = all
                  .where(
                    (e) =>
                        e.situation == SituationEdl.finalise &&
                        !e.locataireAccepte,
                  )
                  .toList();
              final entrees = all.where((e) => e.typeEdl == 'entree').toList();
              final sorties = all.where((e) => e.typeEdl == 'sortie').toList();

              // EDL ouverts à un avenant (fenêtre d'avenant encore ouverte).
              final avenantables = all.where(_isAvenantOpen).toList();

              return TabBarView(
                controller: _tabCtrl,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _EdlVisionGeneraleTab(
                    all: all,
                    pending: pending,
                    avenantables: avenantables,
                    onAccepter: _accepter,
                    onVoir: _openDetail,
                    onVisualiser: _openDetail,
                    onAvenant: _openAddition,
                    onSigner: _accepter,
                    onSignerBail: _signerBail,
                  ),
                  _EdlListTab(
                    edls: entrees,
                    emptyMessage: "Aucun état des lieux d'entrée.",
                    avenantables: avenantables,
                    onAvenant: _openAddition,
                    onVoir: _openDetail,
                    onVisualiser: _openDetail,
                    onSigner: _accepter,
                    onSignerBail: _signerBail,
                  ),
                  _EdlListTab(
                    edls: sorties,
                    emptyMessage: 'Aucun état des lieux de sortie.',
                    onVoir: _openDetail,
                    onVisualiser: _openDetail,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _EdlVisionGeneraleTab extends StatelessWidget {
  final List<EtatDesLieuxModel> all;
  final List<EtatDesLieuxModel> pending;
  final List<EtatDesLieuxModel> avenantables;
  final Future<void> Function(EtatDesLieuxModel) onAccepter;
  final void Function(EtatDesLieuxModel) onVoir;
  final void Function(EtatDesLieuxModel) onVisualiser;
  final Future<void> Function(EtatDesLieuxModel) onAvenant;
  final Future<void> Function(EtatDesLieuxModel)? onSigner;
  final Future<void> Function(EtatDesLieuxModel)? onSignerBail;

  const _EdlVisionGeneraleTab({
    required this.all,
    required this.pending,
    required this.avenantables,
    required this.onAccepter,
    required this.onVoir,
    required this.onVisualiser,
    required this.onAvenant,
    this.onSigner,
    this.onSignerBail,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pending.isNotEmpty) ...[
            Row(
              children: [
                Icon(
                  Icons.assignment_late_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  'À signer',
                  style: AppTypography.titleLg.copyWith(color: AppColors.primary),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            ...pending.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: _PendingEdlCard(edl: e, onAccepter: () => onAccepter(e)),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
          ],
          // ── Titre + bouton « Faire une réserve » (à droite, même ligne) ──
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tous les états des lieux',
                  style: AppTypography.titleLg,
                ),
              ),
              if (avenantables.isNotEmpty)
                _AvenantButton(
                  avenantables: avenantables,
                  onAvenant: onAvenant,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (all.isEmpty)
            const EdlLocataireEmptyState()
          else
            _EdlLocataireTable(
              edls: all,
              onVoir: onVoir,
              onVisualiser: onVisualiser,
              onSigner: onSigner,
              onSignerBail: onSignerBail,
            ),
          const SizedBox(height: AppSpacing.xl),
          const SignatureNoticeAccordion(),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bouton « Faire une réserve » + dialog de sélection d'EDL (fenêtre ouverte)

/// Bouton « Faire une réserve » (locataire) : ouvre **toujours** la boîte de
/// sélection des EDL dont la fenêtre de réserves est encore ouverte, puis
/// déclenche [onAvenant] (qui ouvre la fiche sur l'onglet « Réserves »).
///
/// Visible dès que l'EDL est **finalisé** (`isAvenantWindowOpen`), y compris
/// AVANT la signature du locataire — c'est voulu : il relit le document avant
/// de signer et doit pouvoir y noter une remarque (la règle serveur
/// `edl_additions_open` autorise l'insertion tant que `date_finalisation` est
/// nulle).
class _AvenantButton extends StatelessWidget {
  final List<EtatDesLieuxModel> avenantables;
  final Future<void> Function(EtatDesLieuxModel) onAvenant;

  const _AvenantButton({required this.avenantables, required this.onAvenant});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: Perm.edlAddition,
      child: FilledButton.icon(
        onPressed: () async {
          final selected = await showDialog<EtatDesLieuxModel>(
            context: context,
            builder: (_) => _SelectAvenantDialog(edls: avenantables),
          );
          if (selected != null) onAvenant(selected);
        },
        icon: const Icon(Icons.note_add_outlined, size: 16),
        label: const Text('Faire une réserve'),
      ),
    );
  }
}

class _SelectAvenantDialog extends StatelessWidget {
  final List<EtatDesLieuxModel> edls;
  const _SelectAvenantDialog({required this.edls});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Choisir un état des lieux'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sélectionnez le contrat pour lequel vous souhaitez faire une réserve :',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ...edls.map(
              (edl) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: Text(
                  edl.immeubleNom ?? '—',
                  style: AppTypography.bodyMd.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${edl.chambreNom ?? '—'} · '
                  '${reserveWindowText(finalise: true, open: true, windowDays: edl.avenantWindowDaysOrDefault, dateFinalisation: edl.dateFinalisation)}',
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                onTap: () => Navigator.pop(context, edl),
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _EdlListTab extends StatelessWidget {
  final List<EtatDesLieuxModel> edls;
  final String emptyMessage;
  final void Function(EtatDesLieuxModel) onVoir;
  final void Function(EtatDesLieuxModel) onVisualiser;
  // EDL ouverts aux réserves + handler ; null = pas de bouton « Faire une réserve »
  // (ex. onglet Sortie).
  final List<EtatDesLieuxModel>? avenantables;
  final Future<void> Function(EtatDesLieuxModel)? onAvenant;
  final Future<void> Function(EtatDesLieuxModel)? onSigner;
  final Future<void> Function(EtatDesLieuxModel)? onSignerBail;

  const _EdlListTab({
    required this.edls,
    required this.emptyMessage,
    required this.onVoir,
    required this.onVisualiser,
    this.avenantables,
    this.onAvenant,
    this.onSigner,
    this.onSignerBail,
  });

  @override
  Widget build(BuildContext context) {
    final showAvenant =
        avenantables != null && avenantables!.isNotEmpty && onAvenant != null;
    if (edls.isEmpty && !showAvenant) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.description_outlined,
              size: 56,
              color: AppColors.outline,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              emptyMessage,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showAvenant)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: _AvenantButton(
                  avenantables: avenantables!,
                  onAvenant: onAvenant!,
                ),
              ),
            ),
          if (edls.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            )
          else
            _EdlLocataireTable(
              edls: edls,
              onVoir: onVoir,
              onVisualiser: onVisualiser,
              onSigner: onSigner,
              onSignerBail: onSignerBail,
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Jours restants avant la fermeture de la fenêtre d'avenant/additions, ou null
/// s'il n'y a aucune fenêtre ouverte (EDL non finalisé, ou « Sans avenant »
/// configuré côté propriétaire), ou si la finalisation n'a pas encore de date.
int? _avenantJoursRestants(EtatDesLieuxModel e) {
  if (!e.isAvenantWindowOpen) return null;
  final ref = e.dateFinalisation;
  if (ref == null) return null; // finalisé non signé : pas encore de compteur
  final end = ref.add(Duration(days: e.avenantWindowDaysOrDefault));
  final days = end.difference(DateTime.now()).inDays;
  return days < 0 ? 0 : days;
}

/// Tableau des états des lieux du locataire — même présentation que côté
/// propriétaire : barre de filtres ([EdlFilterBar]) + lignes (large) ou cartes
/// (étroit). Le locataire ne voit que les EDL qui le concernent (filtrés en
/// amont par `listForLocataire`).
class _EdlLocataireTable extends StatefulWidget {
  final List<EtatDesLieuxModel> edls;
  final void Function(EtatDesLieuxModel) onVoir;
  final void Function(EtatDesLieuxModel) onVisualiser;
  final Future<void> Function(EtatDesLieuxModel)? onSigner;
  final Future<void> Function(EtatDesLieuxModel)? onSignerBail;

  const _EdlLocataireTable({
    required this.edls,
    required this.onVoir,
    required this.onVisualiser,
    this.onSigner,
    this.onSignerBail,
  });

  @override
  State<_EdlLocataireTable> createState() => _EdlLocataireTableState();
}

class _EdlLocataireTableState extends State<_EdlLocataireTable> {
  EdlTableFilter _filter = EdlTableFilter.empty;

  List<EtatDesLieuxModel> get _filtered =>
      widget.edls.where(_filter.matches).toList();

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: EdlFilterBar(
              filter: _filter,
              edls: widget.edls,
              onChanged: (f) => setState(() => _filter = f),
              modules: const {
                EdlFilterModule.recherche,
                EdlFilterModule.situation,
                EdlFilterModule.typeEdl,
                EdlFilterModule.dateCreation,
                EdlFilterModule.dateFinalisation,
              },
            ),
          ),
          const Divider(height: 1),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Center(
                child: Text(
                  widget.edls.isEmpty
                      ? 'Aucun état des lieux.'
                      : 'Aucun résultat pour ces filtres.',
                  style: AppTypography.bodyMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < AppBreakpoints.edlLocataireTableToCards) {
                  return Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final e in filtered) ...[
                          _EdlLocataireCard(
                            edl: e,
                            onVoir: () => widget.onVoir(e),
                            onVisualiser: () => widget.onVisualiser(e),
                            onSigner: widget.onSigner != null
                                ? () => widget.onSigner!(e)
                                : null,
                            onSignerBail: widget.onSignerBail != null
                                ? () => widget.onSignerBail!(e)
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                      ],
                    ),
                  );
                }
                return Column(
                  children: [
                    const _EdlLocataireHeaderRow(),
                    const Divider(height: 1),
                    for (int i = 0; i < filtered.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _EdlLocataireRow(
                        edl: filtered[i],
                        onVoir: () => widget.onVoir(filtered[i]),
                        onVisualiser: () => widget.onVisualiser(filtered[i]),
                        onSigner: widget.onSigner != null
                            ? () => widget.onSigner!(filtered[i])
                            : null,
                        onSignerBail: widget.onSignerBail != null
                            ? () => widget.onSignerBail!(filtered[i])
                            : null,
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

// Largeurs des colonnes fixes (header + lignes alignés).
const double _kColType = 90;
const double _kColSens = 70;
const double _kColSit = 96;
const double _kColDate = 92;
const double _kColAvenant = 124;
// Colonne actions : bouton « État des lieux » (72, libellé sur 2 lignes) +
// bouton principal (170, « Accepter et signer l'état des lieux » sur 2
// lignes) + espace. Hauteur 44 : cible tactile minimale (HIG/WCAG 2.5.5).
const double _kColEye = 72;
const double _kRowBtnHeight = 44;
const double _kColBtn = 170;
const double _kColAction = _kColEye + AppSpacing.sm + _kColBtn;

class _EdlLocataireHeaderRow extends StatelessWidget {
  const _EdlLocataireHeaderRow();

  Widget _h(
    String s, {
    double? width,
    int? flex,
    TextAlign align = TextAlign.start,
  }) {
    final t = Text(
      s,
      textAlign: align,
      style: AppTypography.labelSm.copyWith(
        color: AppColors.onSurfaceVariant,
        letterSpacing: 0.6,
        fontWeight: FontWeight.w600,
        fontSize: 11,
      ),
    );
    if (flex != null) return Expanded(flex: flex, child: t);
    return SizedBox(width: width, child: t);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 6,
      ),
      child: Row(
        children: [
          _h('IMMEUBLE / CHAMBRE', flex: 3),
          const SizedBox(width: AppSpacing.sm),
          _h('PROPRIÉTAIRE', flex: 2),
          const SizedBox(width: AppSpacing.sm),
          _h('TYPE', width: _kColType, align: TextAlign.center),
          _h('SENS', width: _kColSens, align: TextAlign.center),
          _h('SITUATION', width: _kColSit, align: TextAlign.center),
          _h('DATE', width: _kColDate, align: TextAlign.center),
          _h('RÉSERVES', width: _kColAvenant, align: TextAlign.center),
          const SizedBox(width: _kColAction),
        ],
      ),
    );
  }
}

class _EdlLocataireRow extends StatelessWidget {
  final EtatDesLieuxModel edl;
  final VoidCallback onVoir;
  final VoidCallback onVisualiser;
  final VoidCallback? onSigner;
  final VoidCallback? onSignerBail;

  const _EdlLocataireRow({
    required this.edl,
    required this.onVoir,
    required this.onVisualiser,
    this.onSigner,
    this.onSignerBail,
  });

  /// Le locataire doit-il encore signer le BAIL ? (EDL déjà accepté, bail
  /// éligible, signature bail_locataire absente.)
  bool get _bailASignerParLocataire =>
      edl.situation == SituationEdl.finalise &&
      edl.locataireAccepte &&
      edl.isBailEligible &&
      !edl.bailSignedBy('locataire');

  static final _fmt = DateFormat('dd/MM/yyyy');

  @override
  Widget build(BuildContext context) {
    final jours = _avenantJoursRestants(edl);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  edl.immeubleNom ?? edl.lieuLabel,
                  style: AppTypography.bodyMd.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (edl.chambreNom != null)
                  Text(
                    edl.chambreNom!,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (edl.code != null) _EdlCodeChip(code: edl.code!),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            flex: 2,
            child: Text(
              edl.proprietaireNom ?? '—',
              style: AppTypography.bodyMd,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: _kColType,
            child: Text(
              edl.typeLabel,
              textAlign: TextAlign.center,
              style: AppTypography.labelSm,
            ),
          ),
          SizedBox(
            width: _kColSens,
            child: Text(
              edl.sensLabel,
              textAlign: TextAlign.center,
              style: AppTypography.labelSm,
            ),
          ),
          SizedBox(
            width: _kColSit,
            child: Center(child: EdlParcoursBadge(edl: edl, viewerRole: 'locataire')),
          ),
          SizedBox(
            width: _kColDate,
            child: Text(
              _fmt.format(edl.dateEtatLieux),
              textAlign: TextAlign.center,
              style: AppTypography.labelSm,
            ),
          ),
          SizedBox(
            width: _kColAvenant,
            child: Center(
              child: jours != null
                  ? _AvenantInfoChip(jours: jours)
                  : Text(
                      '—',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
            ),
          ),
          SizedBox(
            width: _kColAction,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Œil « État des lieux » — même composant que la Vision générale du
                // propriétaire (bouton bordé icône + libellé), lisible (≥ 11 px)
                // et d'au moins 44 px de haut.
                SizedBox(
                  width: _kColEye,
                  height: _kRowBtnHeight,
                  child: Tooltip(
                    message: "Visualiser l'état des lieux (lecture seule)",
                    child: OutlinedButton(
                      key: const Key('edl_row_visualiser'),
                      onPressed: onVisualiser,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.borderMd,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.visibility_outlined, size: 16),
                          Text(
                            'État des lieux',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.labelSm.copyWith(
                              fontSize: 11,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                // Action principale — même FilledButton compact que côté
                // propriétaire (Continuer / Accepter et signer l'EDL / Signer bail).
                SizedBox(width: _kColBtn, child: _actionButton()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Bouton d'action principal de la ligne, au style du propriétaire
  /// (`FilledButton.icon` compact) : Voir l'état des lieux → Accepter et signer
  /// l'état des lieux → Signer le bail.
  Widget _actionButton() {
    Widget btn({
      required IconData icon,
      required String label,
      VoidCallback? onPressed,
      required String tooltip,
    }) {
      return Tooltip(
        message: tooltip,
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 14),
            // 2 lignes : « Accepter et signer l'état des lieux » ne tient pas
            // sur une seule dans 170 px à 12 px.
            label: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, _kRowBtnHeight),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              textStyle: AppTypography.labelSm.copyWith(height: 1.15),
            ),
          ),
        ),
      );
    }

    if (edl.situation != SituationEdl.finalise) {
      return btn(
        icon: Icons.edit_outlined,
        label: "Voir l'état des lieux",
        onPressed: onVoir,
        tooltip: "Continuer l'édition de l'état des lieux",
      );
    }
    if (!edl.locataireAccepte && onSigner != null) {
      return btn(
        icon: Icons.draw_outlined,
        label: "Accepter et signer l'état des lieux",
        onPressed: onSigner,
        tooltip: "Accepter et signer l'état des lieux",
      );
    }
    // EDL signé → au tour du BAIL (document distinct).
    if (_bailASignerParLocataire && onSignerBail != null) {
      return btn(
        icon: Icons.history_edu_outlined,
        label: 'Signer le bail',
        onPressed: onSignerBail,
        tooltip: 'Signer le contrat de bail',
      );
    }
    return const SizedBox.shrink();
  }
}

/// Badge du code de référence de l'EDL (monospace, discret).
class _EdlCodeChip extends StatelessWidget {
  final String code;
  const _EdlCodeChip({required this.code});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        code,
        style: AppTypography.labelSm.copyWith(
          color: AppColors.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
          letterSpacing: 0.3,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Pastille « Réserves : N j » indiquant le nombre de jours restants pour faire
/// une réserve (rouge si urgent ≤ 3 jours).
class _AvenantInfoChip extends StatelessWidget {
  final int jours;
  const _AvenantInfoChip({required this.jours});

  @override
  Widget build(BuildContext context) {
    final urgent = jours <= 3;
    final color = urgent ? AppColors.error : AppColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.borderFull,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timelapse, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              reserveChipLabel(jours),
              style: AppTypography.labelSm.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _EdlLocataireCard extends StatelessWidget {
  final EtatDesLieuxModel edl;
  final VoidCallback onVoir;
  final VoidCallback onVisualiser;
  final VoidCallback? onSigner;
  final VoidCallback? onSignerBail;

  const _EdlLocataireCard({
    required this.edl,
    required this.onVoir,
    required this.onVisualiser,
    this.onSigner,
    this.onSignerBail,
  });

  /// Le locataire doit-il encore signer le BAIL ? (EDL déjà accepté, bail
  /// éligible, signature bail_locataire absente.)
  bool get _bailASignerParLocataire =>
      edl.situation == SituationEdl.finalise &&
      edl.locataireAccepte &&
      edl.isBailEligible &&
      !edl.bailSignedBy('locataire');

  static final _fmt = DateFormat('dd/MM/yyyy');

  @override
  Widget build(BuildContext context) {
    final nom = edl.proprietaireNom ?? '—';
    final initial = nom.isNotEmpty ? nom.substring(0, 1).toUpperCase() : '?';
    final typeBailLabel = edl.typeLabel;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primaryFixed,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onPrimaryFixedVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nom,
                      style: AppTypography.bodyMd.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      edl.typeEdl == 'entree' ? 'Entrée' : 'Sortie',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            edl.immeubleNom ?? edl.lieuLabel,
            style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (edl.chambreNom != null)
            Text(
              '${edl.chambreNom} · $typeBailLabel',
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          else
            Text(
              typeBailLabel,
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          if (edl.code != null) _EdlCodeChip(code: edl.code!),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ÉTAT',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        letterSpacing: 0.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _fmt.format(edl.dateEtatLieux),
                      style: AppTypography.bodyMd,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FINALISATION',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        letterSpacing: 0.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      edl.dateFinalisation != null
                          ? _fmt.format(edl.dateFinalisation!)
                          : '—',
                      style: AppTypography.bodyMd.copyWith(
                        color: edl.dateFinalisation == null
                            ? AppColors.onSurfaceVariant
                            : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SITUATION',
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.onSurfaceVariant,
                      letterSpacing: 0.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  EdlParcoursBadge(edl: edl, viewerRole: 'locataire'),
                ],
              ),
            ],
          ),
          if (_avenantJoursRestants(edl) case final j?) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: _AvenantInfoChip(jours: j),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          // Wrap (et non Row) : à 360 px les deux boutons passent à la ligne au
          // lieu de déborder ; chacun fait ≥ 44 px de haut (cible tactile).
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppButton.document(
                label: 'État des lieux',
                icon: Icons.visibility_outlined,
                size: AppButtonSize.compact,
                onPressed: onVisualiser,
              ),
              if (edl.situation != SituationEdl.finalise)
                AppButton.primary(
                  label: "Voir l'état des lieux",
                  icon: Icons.edit_outlined,
                  size: AppButtonSize.compact,
                  onPressed: onVoir,
                )
              else if (!edl.locataireAccepte && onSigner != null)
                AppButton.primary(
                  label: "Accepter et signer l'état des lieux",
                  icon: Icons.draw_outlined,
                  size: AppButtonSize.compact,
                  onPressed: onSigner,
                )
              // EDL signé → au tour du BAIL (document distinct).
              else if (_bailASignerParLocataire && onSignerBail != null)
                AppButton.primary(
                  label: 'Signer le bail',
                  icon: Icons.history_edu_outlined,
                  size: AppButtonSize.compact,
                  onPressed: onSignerBail,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _PendingEdlCard extends StatefulWidget {
  final EtatDesLieuxModel edl;
  final Future<void> Function() onAccepter;

  const _PendingEdlCard({required this.edl, required this.onAccepter});

  @override
  State<_PendingEdlCard> createState() => _PendingEdlCardState();
}

class _PendingEdlCardState extends State<_PendingEdlCard> {
  bool _accepting = false;

  Future<void> _accept() async {
    setState(() => _accepting = true);
    try {
      await widget.onAccepter();
    } finally {
      if (mounted) setState(() => _accepting = false);
    }
  }

  static final _fmt = DateFormat('dd/MM/yyyy');

  @override
  Widget build(BuildContext context) {
    final edl = widget.edl;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryFixed.withValues(alpha: 0.35),
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.description_outlined,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'État des lieux finalisé par '
                  '${edl.proprietaireNom ?? 'votre propriétaire'}',
                  style: AppTypography.titleLg,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _row('Lieu', edl.lieuLabel),
          if (edl.immeubleAdresse != null)
            _row('Adresse', edl.immeubleAdresse!),
          _row('Date', _fmt.format(edl.dateEtatLieux)),
          if (edl.montant != null)
            _row('Montant', '€ ${edl.montant!.toStringAsFixed(2)}'),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.6),
              borderRadius: AppRadius.borderSm,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.verified_outlined,
                  size: 18,
                  color: AppColors.tertiary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    edl.proprietaireSignedAt != null
                        ? 'Le propriétaire a finalisé et signé le '
                              '${_fmt.format(edl.proprietaireSignedAt!)}. '
                              'Il ne reste que votre signature.'
                        : 'Le propriétaire a finalisé et signé ce document. '
                              'Il ne reste que votre signature.',
                    style: AppTypography.bodyMd.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _accepting ? null : _accept,
              child: _accepting
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.onPrimary,
                      ),
                    )
                  : const Text("Accepter et signer l'état des lieux"),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: Text(value, style: AppTypography.bodyMd)),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Page de détail d'un état des lieux (lecture seule, toutes les étapes)

class _EdlDetailPage extends StatefulWidget {
  final EtatDesLieuxModel edl;
  final Future<void> Function() onAccepter;

  /// Retour à la liste (la page vit dans le cadre, pas dans une route).
  final VoidCallback onClose;

  const _EdlDetailPage({
    required this.edl,
    required this.onAccepter,
    required this.onClose,
  });

  @override
  State<_EdlDetailPage> createState() => _EdlDetailPageState();
}

class _EdlDetailPageState extends State<_EdlDetailPage> {
  bool _accepting = false;
  static final _fmt = DateFormat('dd/MM/yyyy');

  static const _wallLabels = {
    'fond': 'Mur du fond',
    'gauche': 'Mur gauche',
    'droit': 'Mur droit',
    'porte': "Mur d'entrée / Porte",
  };

  Future<void> _accept() async {
    setState(() => _accepting = true);
    try {
      await widget.onAccepter();
      if (mounted) widget.onClose();
    } catch (e) {
      if (mounted) {
        setState(() => _accepting = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    }
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text,
      style: AppTypography.labelSm.copyWith(
        color: AppColors.onSurfaceVariant,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _infoCard(List<Widget> rows) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      borderRadius: AppRadius.borderMd,
      border: Border.all(color: AppColors.outlineVariant),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
  );

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 180,
          child: Text(
            label,
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: Text(value, style: AppTypography.bodyMd)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final edl = widget.edl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTopBar(
          title: edl.typeEdl == 'entree'
              ? "État des lieux d'entrée"
              : 'État des lieux de sortie',
          leading: IconButton.outlined(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Retour',
            onPressed: widget.onClose,
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Carte statut ─────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLowest,
                    borderRadius: AppRadius.borderMd,
                    border: Border.all(color: AppColors.outlineVariant),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              edl.typeEdl == 'entree'
                                  ? "État des lieux d'entrée"
                                  : 'État des lieux de sortie',
                              style: AppTypography.titleLg,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              edl.lieuLabel,
                              style: AppTypography.bodyMd.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Le ${_fmt.format(edl.dateEtatLieux)}',
                              style: AppTypography.bodyMd.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      EdlParcoursBadge(edl: edl, viewerRole: 'locataire'),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // ── Propriétaire ──────────────────────────────────────────
                if (edl.proprietaireNom != null) ...[
                  _sectionTitle('PROPRIÉTAIRE'),
                  _infoCard([_infoRow('Nom', edl.proprietaireNom!)]),
                  const SizedBox(height: AppSpacing.lg),
                ],

                // ── Lieu ──────────────────────────────────────────────────
                _sectionTitle('LIEU'),
                _infoCard([
                  _infoRow('Immeuble', edl.immeubleNom ?? '—'),
                  if (edl.immeubleAdresse != null)
                    _infoRow('Adresse', edl.immeubleAdresse!),
                  if (edl.chambreNom != null)
                    _infoRow('Chambre', edl.chambreNom!),
                ]),
                const SizedBox(height: AppSpacing.lg),

                // ── Détails ───────────────────────────────────────────────
                _sectionTitle('DÉTAILS'),
                _infoCard([
                  _infoRow('Type de bail', edl.typeLabel),
                  _infoRow(
                    'Date état des lieux',
                    _fmt.format(edl.dateEtatLieux),
                  ),
                  if (edl.dateFinalisation != null)
                    _infoRow(
                      'Date de finalisation',
                      _fmt.format(edl.dateFinalisation!),
                    ),
                  if (edl.montant != null)
                    _infoRow('Montant', '€ ${edl.montant!.toStringAsFixed(2)}'),
                ]),
                const SizedBox(height: AppSpacing.lg),

                // ── Notes ─────────────────────────────────────────────────
                if (edl.notes != null && edl.notes!.isNotEmpty) ...[
                  _sectionTitle('NOTES'),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainerLow,
                      borderRadius: AppRadius.borderMd,
                      border: Border.all(color: AppColors.outlineVariant),
                    ),
                    child: Text(edl.notes!, style: AppTypography.bodyMd),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],

                // ── Observations des murs ─────────────────────────────────
                if (edl.observations.isNotEmpty) ...[
                  _sectionTitle('ÉTAT DE LA CHAMBRE'),
                  ...edl.observations.entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLow,
                          borderRadius: AppRadius.borderMd,
                          border: Border.all(color: AppColors.outlineVariant),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _wallLabels[entry.key] ?? entry.key,
                              style: AppTypography.labelSm.copyWith(
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.5,
                              ),
                            ),
                            if (entry.value.description != null &&
                                entry.value.description!.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                entry.value.description!,
                                style: AppTypography.bodyMd,
                              ),
                            ],
                            if (entry.value.photos.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.sm),
                              SizedBox(
                                height: 80,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: entry.value.photos.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (_, i) => ClipRRect(
                                    borderRadius: AppRadius.borderSm,
                                    child: PrivateImage(
                                      ref: entry.value.photos[i],
                                      width: 80,
                                      height: 80,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],

                // ── Signature ─────────────────────────────────────────────
                if (edl.situation == SituationEdl.finalise) ...[
                  _sectionTitle('SIGNATURE'),
                  edl.locataireAccepte
                      ? Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: AppColors.secondaryFixed.withValues(
                              alpha: 0.3,
                            ),
                            borderRadius: AppRadius.borderMd,
                            border: Border.all(
                              color: AppColors.secondary.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outlined,
                                color: AppColors.secondary,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Vous avez accepté et signé cet état des lieux.',
                                  style: AppTypography.bodyMd,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: AppColors.primaryFixed.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: AppRadius.borderMd,
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Cet état des lieux a été finalisé par votre '
                                'propriétaire et attend votre signature.',
                                style: AppTypography.bodyMd,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: _accepting ? null : _accept,
                                  child: _accepting
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.onPrimary,
                                          ),
                                        )
                                      : const Text("Accepter et signer l'état des lieux"),
                                ),
                              ),
                            ],
                          ),
                        ),
                ],
              ],
            ),
          ),
        ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Gestion de la signature du locataire (profil)

class _LocataireSignatureSection extends StatelessWidget {
  const _LocataireSignatureSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ma signature', style: AppTypography.titleLg),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Signature utilisée lors de l\'acceptation des états des lieux.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const SignatureManagerSection(),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _DangerZoneSection extends StatelessWidget {
  final Future<bool> hasContratsFuture;
  final bool isDeleting;
  final VoidCallback onDelete;

  const _DangerZoneSection({
    required this.hasContratsFuture,
    required this.isDeleting,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Zone dangereuse',
          style: AppTypography.titleLg.copyWith(color: AppColors.error),
        ),
        const SizedBox(height: AppSpacing.md),
        FutureBuilder<bool>(
          future: hasContratsFuture,
          builder: (context, snapshot) {
            final hasContracts = snapshot.data ?? false;
            final loading = snapshot.connectionState != ConnectionState.done;

            return Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.errorContainer.withValues(alpha: 0.15),
                borderRadius: AppRadius.borderMd,
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Supprimer mon compte',
                    style: AppTypography.bodyMd.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    hasContracts
                        ? 'Impossible de supprimer votre compte : vous avez des contrats enregistrés à votre nom.'
                        : 'Cette action est irréversible. Toutes vos données seront définitivement supprimées.',
                    style: AppTypography.bodyMd.copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: BorderSide(color: AppColors.error),
                      ),
                      onPressed: (hasContracts || loading || isDeleting)
                          ? null
                          : onDelete,
                      icon: isDeleting
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.error,
                              ),
                            )
                          : const Icon(Icons.delete_forever_outlined, size: 18),
                      label: Text(
                        isDeleting ? 'Suppression…' : 'Supprimer mon compte',
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Section Documents (Baux + Garants)

/// Sous-sections de « Documents », dans l'ordre des onglets / du `TabBarView`.
const List<String> _kDocumentsSubsections = [
  'Mes baux',
  'Garants',
  'Contrats archivés',
  'Mon dossier',
];

class _DocumentsSection extends StatefulWidget {
  /// Onglet ouvert à l'entrée : 0 = Mes baux, 1 = Garants.
  final int initialTab;
  final bool showTabBar;
  const _DocumentsSection({
    super.key,
    this.initialTab = 0,
    this.showTabBar = true,
  });

  @override
  State<_DocumentsSection> createState() => _DocumentsSectionState();
}

class _DocumentsSectionState extends State<_DocumentsSection>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Le titre est la sous-section active (Mes baux / Garants / …) : avec
        // la barre d'onglets masquée (sous-menus de la sidebar), l'écran dit
        // toujours où l'on est. Titre seul (pas de sous-titre) : un sous-titre
        // ajouterait ~5 px et ferait « sauter » la page entre deux menus.
        AnimatedBuilder(
          animation: _tabCtrl,
          builder: (_, _) =>
              _LocataireSectionBar(title: _kDocumentsSubsections[_tabCtrl.index]),
        ),
        if (widget.showTabBar)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: AppTabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Mes baux'),
                Tab(text: 'Garants'),
                Tab(text: 'Contrats archivés'),
                Tab(text: 'Mon dossier'),
              ],
            ),
          ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            // Pas de balayage du contenu (changement d'onglet au tap seul).
            physics: const NeverScrollableScrollPhysics(),
            children: const [
              _BauxLocataireTab(),
              GarantsPage(),
              ContratArchivesView(),
              MonDossierPage(),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Onglet Baux ──────────────────────────────────────────────────────────────

class _BauxLocataireTab extends StatefulWidget {
  const _BauxLocataireTab();

  @override
  State<_BauxLocataireTab> createState() => _BauxLocataireTabState();
}

class _BauxLocataireTabState extends State<_BauxLocataireTab> {
  late Future<List<EtatDesLieuxModel>> _future;
  static final _dateFmt = DateFormat('dd/MM/yyyy');

  @override
  void initState() {
    super.initState();
    _reload();
  }

  /// Ouvre l'aperçu du bail après vérification de la signature du locataire :
  /// si le bail ne porte pas encore sa signature, propose de l'apposer
  /// (création si nécessaire) avant l'ouverture.
  Future<void> _openBail(EtatDesLieuxModel edl) async {
    // Bail déjà signé par les deux parties → consultation seule (verrouillé).
    if (edl.bailFullySigned) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              BailPdfPreviewPage(edl: edl, role: 'locataire', readOnly: true),
        ),
      );
      if (mounted) _reload();
      return;
    }
    final signed = await ensureBailSignature(context, edl, role: 'locataire');
    if (signed == null || !mounted) return;
    // Signature tout juste posée → retour à la liste, sans rouvrir le PDF.
    if (bailJustSigned(before: edl, after: signed, role: 'locataire')) {
      _reload();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BailPdfPreviewPage(edl: signed, role: 'locataire'),
      ),
    );
    if (mounted) _reload();
  }

  void _reload() {
    final uid = AuthService.currentUser?.id ?? '';
    final f = EtatDesLieuxDatasource.listForLocataire(uid).then(
      (list) =>
          list
              .where((e) => e.typeEdl == 'entree' && e.locataireAccepte)
              .toList()
            ..sort(
              (a, b) => (b.dateDebutBail ?? b.dateEtatLieux).compareTo(
                a.dateDebutBail ?? a.dateEtatLieux,
              ),
            ),
    );
    setState(() {
      _future = f;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<EtatDesLieuxModel>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return AppErrorState(error: snap.error!, onRetry: _reload);
        }
        final list = snap.data ?? [];

        if (list.isEmpty) {
          return const AppEmptyState(
            icon: Icons.description_outlined,
            title: 'Aucun bail signé',
            message:
                'Vos baux apparaissent ici après avoir\naccepté et signé un état des lieux.',
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.md,
          ),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final edl = list[i];
            final debut = edl.dateDebutBail ?? edl.dateEtatLieux;
            final fin = edl.dateFinBail;
            final lieu = edl.chambreNom != null
                ? '${edl.immeubleNom ?? ''} · ${edl.chambreNom}'
                : (edl.immeubleNom ?? '—');
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                vertical: AppSpacing.sm,
              ),
              leading: CircleAvatar(
                backgroundColor: AppColors.primaryFixed,
                child: Icon(
                  Icons.description_outlined,
                  color: AppColors.primary,
                  size: 18,
                ),
              ),
              title: Text(lieu, style: AppTypography.bodyMd),
              subtitle: Text(
                '${_dateFmt.format(debut)}  →  ${fin != null ? _dateFmt.format(fin) : "En cours"}',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              trailing: OutlinedButton.icon(
                key: Key('bail_action_${edl.id}'),
                onPressed: () => _openBail(edl),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: Text(bailActionLabelFor(edl, viewerRole: 'locataire')),
              ),
            );
          },
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Section Finances (locataire) — loyers mensuels à payer (lecture seule)
// ═════════════════════════════════════════════════════════════════════════════

class _FinancesSection extends StatefulWidget {
  const _FinancesSection();

  @override
  State<_FinancesSection> createState() => _FinancesSectionState();
}

class _FinancesSectionState extends State<_FinancesSection> {
  late Future<List<RecetteModel>> _future;
  // Carte « Comment payer ? » : coordonnées du bailleur de chaque bail finalisé.
  late Future<List<BailPaiementInfo>> _payFuture;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final uid = AuthService.currentUser?.id;
    if (uid == null) {
      _future = Future.value([]);
      _payFuture = Future.value([]);
    } else {
      final f = RecettesDatasource.listByLocataire(uid);
      final pay = f
          .then((r) => _loadPaiementInfos(uid, r))
          .catchError((_) => <BailPaiementInfo>[]);
      setState(() {
        _future = f;
        _payFuture = pay;
      });
    }
  }

  /// Un [BailPaiementInfo] par bail d'entrée finalisé du locataire (signé ou à
  /// signer) : bien, prise d'effet, prochaine échéance et coordonnées du
  /// bailleur (RPC, `null` si non renseignées). Best-effort : jamais d'erreur
  /// remontée à l'écran Finances.
  Future<List<BailPaiementInfo>> _loadPaiementInfos(
    String uid,
    List<RecetteModel> recettes,
  ) async {
    final edls = (await EtatDesLieuxDatasource.listForLocataire(uid)).where(
      (e) =>
          e.actif &&
          e.isBailEligible &&
          e.situation == SituationEdl.finalise,
    );
    String? monNom;
    try {
      monNom = (await AuthService.loadCurrentProfile())?.fullName;
    } catch (_) {} // best-effort : le nom n'est qu'un libellé de repli
    final out = <BailPaiementInfo>[];
    for (final e in edls) {
      final methods = await PaymentMethodsDatasource.forBail(
        e.id,
        bailleurId: e.proprietaireId,
      );
      final prochaines =
          recettes
              .where(
                (r) =>
                    r.edlId == e.id &&
                    !r.isRemboursement &&
                    r.statut != 'recu' &&
                    !(r.notes ?? '').startsWith('Dépôt de garantie'),
              )
              .map((r) => r.dateEcheance)
              .toList()
            ..sort();
      out.add(
        BailPaiementInfo(
          edlId: e.id,
          bien: bienLabel(e.immeubleNom, e.chambreNom),
          locataireNom: e.locataireNom ?? monNom,
          bailleurNom: e.proprietaireNom,
          signe: e.bailFullySigned,
          locataireASigne: e.bailLocataireSignedAt != null ||
              (e.bailLocataireSignatureUrl ?? '').isNotEmpty,
          debutBail: e.dateDebutBail,
          prochaineEcheance: prochaines.isEmpty ? null : prochaines.first,
          methods: methods,
        ),
      );
    }
    return out;
  }

  /// Carte « Comment payer ? » (vide tant que le chargement n'a rien donné).
  Widget _payCard() => FutureBuilder<List<BailPaiementInfo>>(
    future: _payFuture,
    builder: (ctx, snap) => CommentPayerCard(infos: snap.data ?? const []),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LocataireSectionBar(title: 'Mes Finances'),
        Expanded(
          child: FutureBuilder<List<RecetteModel>>(
            future: _future,
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return AppErrorState(error: snap.error!, onRetry: _load);
              }
              return LocataireRecettesView(
                recettes: snap.data ?? const [],
                payCardBuilder: _payCard,
              );
            },
          ),
        ),
      ],
    );
  }
}
