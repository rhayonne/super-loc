import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/help_index.dart';
import 'package:habitafrance/presentation/widgets/help_search_section.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/messages.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/facture.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/users/proprietaires/entreprise_config_page.dart';
import 'package:habitafrance/presentation/finances/factures_list_page.dart';
import 'package:habitafrance/presentation/finances/fournisseurs_page.dart';
import 'package:habitafrance/presentation/finances/nouvelle_facture_page.dart';
import 'package:habitafrance/presentation/nav/app_nav_sidebar.dart';
import 'package:habitafrance/presentation/nav/app_sidebar.dart';
import 'package:habitafrance/presentation/users/proprietaires/creer_chambre_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/agenda_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/documentation_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/etat_de_lieux_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/interactions_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/mon_profil_proprietaire_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/vue_generale_page.dart';
import 'package:habitafrance/presentation/chambres/chambre_detail_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/immeuble_detail_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/inventaire_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/lots_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/mes_chambres_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/mes_immeubles_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/nouveau_immeuble_page.dart';
import 'package:habitafrance/presentation/tour/guided_tours.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Destinations de l'index d'aide ouvrables par le propriétaire (voir
/// [kProprietaireHelpDestinations]) ; doit rester en phase avec
/// [_goToHelpDestination].
const Set<HelpDestination> _kHelpNavigable = kProprietaireHelpDestinations;

enum _Section {
  vueGenerale,
  gestion,
  agenda,
  finances,
  fournisseurs,
  etatDesLieux,
  documentation,
  interactions,
  monProfil,
}

// ─────────────────────────────────────────────────────────────────────────────

class ProprietaireProfilPage extends StatefulWidget {
  const ProprietaireProfilPage({super.key});

  @override
  State<ProprietaireProfilPage> createState() => _ProprietaireProfilPageState();
}

class _ProprietaireProfilPageState extends State<ProprietaireProfilPage>
    with SingleTickerProviderStateMixin, RealtimeRefreshMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // Clé stable du contenu : préserve l'état des pages de section (ex. un EDL
  // ouvert) quand la mise en page change (drawer ↔ sidebar) au redimensionnement.
  final _contentKey = GlobalKey();
  late final SidebarXController _navCtrl;
  late final TabController _gestionTabCtrl;

  _Section _section = _Section.vueGenerale;

  // Formulário immeuble
  bool _showImmeubleForm = false;
  ImmeublesModel? _editingImmeuble;
  bool _tourImmeuble = false; // démarrer le tour guidé à l'ouverture du form

  // Detalhe immeuble
  bool _showImmeubleDetail = false;
  ImmeublesModel? _detailImmeuble;
  List<ChambreModel> _detailChambres = [];

  // Fiche d'annonce d'une chambre ouverte depuis Messages (« Voir l'annonce »),
  // rendue dans le cadre (sidebar conservée).
  int? _detailChambreId;

  // Formulário chambre
  bool _showChambreForm = false;
  ChambreModel? _editingChambre;
  // Immeuble pré-rempli quand on crée une chambre depuis le détail d'immeuble.
  int? _chambrePrefilledImmeubleId;
  // Vrai si le formulaire chambre a été ouvert depuis le détail d'immeuble
  // (→ on y revient après enregistrement/annulation).
  bool _chambreFromDetail = false;

  // Pré-sélection du formulaire « Ajouter un article » après la création d'une
  // chambre (action « Inventaire » du message). `_invSeq` re-clé la page pour
  // qu'elle s'ouvre sur le formulaire ; les ids sont effacés dès qu'on change
  // de section (voir `_changeSection`) pour ne pas rouvrir le formulaire au
  // retour.
  int _invSeq = 0;
  int? _invInitialImmeubleId;
  int? _invInitialChambreId;

  // Formulário / detalhe facture
  bool _showFactureForm = false;
  FactureModel? _factureTarget;
  bool _factureReadOnly = false;
  int? _facturePrefilledImmeubleId;

  // Pesquisa
  final _searchCtrl = TextEditingController();
  Timer? _drawerCloseTimer;
  String _searchQuery = '';

  // Sous-onglet courant des sections à sous-menus (piloté par la sidebar).
  int _finSub = 0;
  int _docSub = 0;
  int _edlSub = 0;

  // Discussion à ouvrir dans Interactions (clic sur une notification
  // « Nouvelle demande de contact »). Remis à zéro à chaque changement de section.
  int? _openDemandeId;

  // Perfil do usuário atual (para detectar admin de groupe → config entreprise).
  UsersClient? _profile;

  // Configuration entreprise (admin de groupe) — renderiza no frame principal.
  bool _showEntrepriseConfig = false;

  // Pastille du menu « Interactions » : demandes de contact non établies +
  // messages reçus non lus. Les notifications proprement dites (garant
  // requis, bail à signer…) sont visibles dans la Vue générale (dashboard),
  // pas comptées ici. Recalculé sur changement Realtime.
  int _interactionsBadge = 0;

  @override
  Set<String> get watchedEntities => {'demandes', 'messages'};

  @override
  void onRealtimeChange() => _refreshBadges();

  Future<void> _refreshBadges() async {
    try {
      // Nouveau modèle : chaque prise de contact arrive avec un premier message
      // non lu → la pastille = **messages reçus non lus** (couvre les demandes
      // nouvelles + les fils en cours), sans double comptage.
      final msgNonLus = await MessagesDatasource.unreadCount(refresh: true);
      if (!mounted) return;
      setState(() => _interactionsBadge = msgNonLus);
    } catch (_) {
      // best-effort : pastille non bloquante
    }
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _refreshBadges();
    _gestionTabCtrl = TabController(length: 4, vsync: this);
    // Rebuild la sidebar quand le sous-onglet de Gestion change (état sélectionné).
    _gestionTabCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _navCtrl = SidebarXController(
      selectedIndex: 0,
      extended: true,
    );
    _searchCtrl.addListener(() {
      setState(() => _searchQuery = _searchCtrl.text.trim());
      // Écran étroit : la recherche vit dans le tiroir ; quand une réponse
      // « Aide » apparaît on le ferme pour qu'elle ne reste pas cachée dessous.
      // Avec un délai : fermer dès la 1re lettre ferait disparaître le champ
      // (et le clavier) en pleine saisie.
      _drawerCloseTimer?.cancel();
      _drawerCloseTimer = Timer(kHelpDrawerCloseDelay, () {
        if (!mounted) return;
        if (shouldCloseDrawerForHelp(
          drawerOpen: _scaffoldKey.currentState?.isDrawerOpen ?? false,
          query: _searchQuery,
        )) {
          _scaffoldKey.currentState?.closeDrawer();
        }
      });
    });
    // Deep-link depuis le manuel (« Tour guidé ») : `?tour=immeuble` ouvre le
    // formulaire de création d'immeuble avec le tour guidé automatiquement. Le
    // paramètre a été mémorisé dans PendingTour (l'URL l'a perdu au redirect).
    if (PendingTour.consume() == 'immeuble') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openImmeubleCreation(tour: true);
      });
    }
  }

  @override
  void dispose() {
    _gestionTabCtrl.dispose();
    _navCtrl.dispose();
    _drawerCloseTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final p = await AuthService.loadCurrentProfile();
      if (mounted) setState(() => _profile = p);
    } catch (e) {
      // Non bloquant : l'en-tête perd juste le libellé du type de compte ;
      // les pages qui ont besoin du profil le rechargent elles-mêmes.
      debugPrint('[proprietaire_profil] profil illisible : $e');
    }
  }

  // ── Navegação ──────────────────────────────────────────────────────────────

  /// Navigation demandée depuis la sidebar (feuille ou en-tête de groupe).
  /// Si un formulaire est ouvert, demande confirmation avant de quitter.
  void _requestSection(_Section s) {
    if (_showImmeubleForm || _showChambreForm) {
      _askLeaveFormRun(() => _changeSection(s));
      return;
    }
    _changeSection(s);
  }

  /// Ouvre la section Gestion sur le sous-onglet [i] (Mes Propriétés / Mes
  /// Chambres / Inventaire) — pilotée par le sous-menu de la sidebar.
  void _openGestionTab(int i) {
    void go() {
      _changeSection(_Section.gestion);
      _gestionTabCtrl.index = i;
      if (mounted) setState(() {});
    }

    if (_showImmeubleForm || _showChambreForm) {
      _askLeaveFormRun(go);
    } else {
      go();
    }
  }

  /// Ouvre une section à sous-menus sur le sous-onglet demandé (Finances,
  /// Documentation, Interactions), en appliquant [apply] (maj du sous-index).
  void _openSub(_Section s, VoidCallback apply) {
    void go() {
      _changeSection(s);
      apply();
      if (mounted) setState(() {});
    }

    if (_showImmeubleForm || _showChambreForm) {
      _askLeaveFormRun(go);
    } else {
      go();
    }
  }

  /// Ouvre l'écran visé par une entrée d'aide (clic dans les résultats de la
  /// recherche globale). La recherche est vidée par `_changeSection`.
  void _goToHelpDestination(HelpDestination d) {
    switch (d) {
      case HelpDestination.vueGenerale:
        _openSub(_Section.vueGenerale, () {});
      case HelpDestination.gestionImmeubles:
        _openGestionTab(0);
      case HelpDestination.gestionChambres:
        _openGestionTab(1);
      case HelpDestination.gestionInventaire:
        _openGestionTab(2);
      case HelpDestination.gestionLots:
        _openGestionTab(3);
      case HelpDestination.agenda:
        _openSub(_Section.agenda, () {});
      case HelpDestination.fournisseurs:
        _openSub(_Section.fournisseurs, () {});
      case HelpDestination.edlVision:
        _openSub(_Section.etatDesLieux, () => _edlSub = 0);
      case HelpDestination.edlEntree:
        _openSub(_Section.etatDesLieux, () => _edlSub = 1);
      case HelpDestination.edlSortie:
        _openSub(_Section.etatDesLieux, () => _edlSub = 2);
      case HelpDestination.edlVetuste:
        _openSub(_Section.etatDesLieux, () => _edlSub = 3);
      case HelpDestination.financesVue:
        _openSub(_Section.finances, () => _finSub = 0);
      case HelpDestination.financesRecettes:
        _openSub(_Section.finances, () => _finSub = 1);
      case HelpDestination.financesFactures:
        _openSub(_Section.finances, () => _finSub = 2);
      case HelpDestination.documentationVue:
        _openSub(_Section.documentation, () => _docSub = 0);
      case HelpDestination.documentationBaux:
        _openSub(_Section.documentation, () => _docSub = 1);
      case HelpDestination.documentationSignature:
        _openSub(_Section.documentation, () => _docSub = 2);
      case HelpDestination.documentationArchives:
        _openSub(_Section.documentation, () => _docSub = 3);
      case HelpDestination.interactionsMessages:
        _openSub(_Section.interactions, () {});
      case HelpDestination.monProfil:
        _openSub(_Section.monProfil, () {});
      // Destinations du locataire : pas de menu correspondant ici.
      case HelpDestination.locataireEdl:
      case HelpDestination.locataireFinances:
      case HelpDestination.locataireBaux:
      case HelpDestination.locataireGarants:
      case HelpDestination.locataireDossier:
      case HelpDestination.locataireDiscussions:
        break;
    }
  }

  Future<void> _askLeaveFormRun(VoidCallback run) async {
    final choice = await showUnsavedChangesDialog(context);
    if (!mounted) return;
    if (choice != UnsavedChoice.cancel) run();
  }

  void _changeSection(_Section s) {
    setState(() {
      _section = s;
      _openDemandeId = null;
      _detailChambreId = null;
      _showEntrepriseConfig = false;
      _showImmeubleForm = false;
      _showImmeubleDetail = false;
      _showChambreForm = false;
      _showFactureForm = false;
      _editingImmeuble = null;
      _detailImmeuble = null;
      _detailChambres = [];
      _editingChambre = null;
      _factureTarget = null;
      _facturePrefilledImmeubleId = null;
      _invInitialImmeubleId = null;
      _invInitialChambreId = null;
      _searchCtrl.clear();
    });
  }

  void _openImmeubleCreation({bool tour = false}) => setState(() {
    _editingImmeuble = null;
    _tourImmeuble = tour;
    _showImmeubleForm = true;
    _showImmeubleDetail = false;
    _showChambreForm = false;
    _showFactureForm = false;
  });

  /// Demande à l'utilisateur s'il veut le tour guidé pour créer un immeuble,
  /// puis ouvre le formulaire en conséquence (déclenché par le bouton « ? »).
  Future<void> _askImmeubleTour() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.school_outlined, color: AppColors.primary, size: 34),
        title: const Text('Tour guidé'),
        content: const Text(
          "Souhaitez-vous être guidé pas à pas pour créer un immeuble ?\n\n"
          "À la fin, vous pourrez conserver l'immeuble créé ou le supprimer.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Non merci')),
          AppButton.primary(label: 'Oui, me guider', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    _openImmeubleCreation(tour: ok == true);
  }

  void _openImmeubleEdition(ImmeublesModel imm) => setState(() {
    _editingImmeuble = imm;
    _showImmeubleForm = true;
    _showChambreForm = false;
    _showFactureForm = false;
  });

  void _openImmeubleDetail(ImmeublesModel imm, List<ChambreModel> chambres) =>
      setState(() {
        _detailImmeuble = imm;
        _detailChambres = chambres;
        _showImmeubleDetail = true;
        _showImmeubleForm = false;
        _showChambreForm = false;
        _showFactureForm = false;
      });

  void _openChambreCreation() => setState(() {
    _editingChambre = null;
    _chambrePrefilledImmeubleId = null;
    _chambreFromDetail = false;
    _showChambreForm = true;
    _showImmeubleForm = false;
    _showFactureForm = false;
  });

  /// Action du message « Immeuble créé. Ensuite : ajoutez une chambre. » : ouvre
  /// le formulaire de chambre sous Gestion Immobilière › Mes Chambres. Appelée
  /// depuis un snackbar (jusqu'à 8 s après) : on vérifie que l'écran existe encore.
  ///
  /// [immeubleId] = l'immeuble qui vient d'être créé : il arrive pré-sélectionné
  /// dans le formulaire (le propriétaire n'a pas à le rechercher).
  void _ajouterChambreApresImmeuble(int immeubleId) {
    if (!mounted) return;
    _changeSection(_Section.gestion);
    _gestionTabCtrl.index = 1;
    _openChambreCreation();
    setState(() => _chambrePrefilledImmeubleId = immeubleId);
  }

  /// Action « Inventaire » du message affiché après la création d'une chambre :
  /// ouvre Gestion Immobilière › Inventaire (même garde que ci-dessus).
  ///
  /// Le formulaire « Ajouter un article » s'ouvre directement, avec l'immeuble
  /// et la chambre qui viennent d'être créés pré-sélectionnés.
  void _ouvrirInventaireApresChambre(int immeubleId, int? chambreId) {
    if (!mounted) return;
    _openGestionTab(2);
    setState(() {
      _invSeq++;
      _invInitialImmeubleId = immeubleId;
      _invInitialChambreId = chambreId;
    });
  }

  void _openChambreEdition(ChambreModel ch) => setState(() {
    _editingChambre = ch;
    _showChambreForm = true;
    _showImmeubleForm = false;
    _showFactureForm = false;
  });

  // Crée une chambre depuis le détail d'un immeuble : l'immeuble est
  // pré-rempli et on revient au détail après enregistrement/annulation.
  void _openChambreCreationFromDetail(int immeubleId) => setState(() {
    _editingChambre = null;
    _chambrePrefilledImmeubleId = immeubleId;
    _chambreFromDetail = true;
    _showChambreForm = true;
    _showImmeubleForm = false;
    _showFactureForm = false;
  });

  // Supprime une chambre depuis la fiche immeuble (après confirmation) puis
  // recharge la liste. Comme `immeuble_id` est NOT NULL, retirer la chambre de
  // l'immeuble revient à la supprimer du système.
  Future<void> _deleteChambreFromDetail(ChambreModel c) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer la chambre'),
        content: Text(
          'La chambre « ${c.roomName} » sera supprimée définitivement '
          '(avec son inventaire). Cette action est irréversible.',
        ),
        actions: [
          AppButton.cancel(
            label: 'Annuler',
            onPressed: () => Navigator.pop(context, false),
          ),
          AppButton.delete(
            label: 'Supprimer',
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ChambresDatasource.delete(c.id);
      final imm = _detailImmeuble;
      final chambres = imm == null
          ? <ChambreModel>[]
          : await ChambresDatasource.listByImmeubles([imm.id]);
      if (!mounted) return;
      setState(() => _detailChambres = chambres);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    }
  }

  // Recharge les chambres du détail puis revient à la fiche immeuble.
  Future<void> _returnToDetailReloadChambres() async {
    final imm = _detailImmeuble;
    if (imm == null) {
      _closeForm();
      return;
    }
    List<ChambreModel> chambres = _detailChambres;
    try {
      chambres = await ChambresDatasource.listByImmeubles([imm.id]);
    } catch (e) {
      // best-effort : on garde la liste déjà affichée (éventuellement un peu
      // ancienne) plutôt que de bloquer le retour à la fiche.
      debugPrint('[proprietaire_profil] rechargement chambres : $e');
    }
    if (!mounted) return;
    setState(() {
      _detailChambres = chambres;
      _showChambreForm = false;
      _editingChambre = null;
      _chambrePrefilledImmeubleId = null;
      _chambreFromDetail = false;
    });
  }

  void _openFactureCreation({int? immeubleId}) => setState(() {
    _factureTarget = null;
    _factureReadOnly = false;
    _facturePrefilledImmeubleId = immeubleId;
    _showFactureForm = true;
    _showImmeubleForm = false;
    _showChambreForm = false;
  });

  void _openFacture(FactureModel f, {required bool readOnly}) => setState(() {
    _factureTarget = f;
    _factureReadOnly = readOnly;
    _showFactureForm = true;
    _showImmeubleForm = false;
    _showChambreForm = false;
  });

  void _openRecetteCreation() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Fonctionnalité Recettes à venir.')),
    );
  }

  void _closeForm() => setState(() {
    _showImmeubleForm = false;
    _tourImmeuble = false;
    _showImmeubleDetail = false;
    _showChambreForm = false;
    _showFactureForm = false;
    _editingImmeuble = null;
    _detailImmeuble = null;
    _detailChambres = [];
    _editingChambre = null;
    _factureTarget = null;
    _facturePrefilledImmeubleId = null;
  });

  void _closeImmeubleDetail() => setState(() {
    _showImmeubleDetail = false;
    _detailImmeuble = null;
    _detailChambres = [];
  });

  void _closeImmeubleForm() => setState(() {
    _showImmeubleForm = false;
    _tourImmeuble = false;
    _editingImmeuble = null;
  });

  void _closeChambreForm() => setState(() {
    _showChambreForm = false;
    _editingChambre = null;
  });

  Future<void> _doLogout() async {
    await AuthService.signOut();
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
    }
  }

  // ── Conteúdo central ───────────────────────────────────────────────────────

  // Fecha o formulário de factura e volta ao detalhe do immeuble se era de lá.
  void _closeFactureForm() => setState(() {
    _showFactureForm = false;
    _factureTarget = null;
    _facturePrefilledImmeubleId = null;
    // _showImmeubleDetail / _detailImmeuble são mantidos para voltar ao detalhe.
  });

  Widget _buildContent() {
    if (_searchQuery.isNotEmpty) {
      // Section « Aide » (où faire … ?) au-dessus des résultats de biens.
      return SearchResultsWithHelp(
        query: _searchQuery,
        navigable: _kHelpNavigable,
        onNavigate: _goToHelpDestination,
        child: _SearchResultsPage(
          query: _searchQuery,
          onVoirDetailImmeuble: (imm, chbrs) {
            _searchCtrl.clear();
            _openImmeubleDetail(imm, chbrs);
          },
          onModifierChambre: (c) {
            _searchCtrl.clear();
            _openChambreEdition(c);
          },
        ),
      );
    }
    // Formulário de factura tem prioridade sobre qualquer outra vista.
    if (_showFactureForm) {
      if (_factureTarget != null) {
        return FactureDetailOverlay(
          facture: _factureTarget!,
          readOnly: _factureReadOnly,
          onClose: _closeFactureForm,
          onSaved: _closeFactureForm,
        );
      }
      // Decide o callback de "voltar" consoante a origem.
      final onBack = _showImmeubleDetail ? _closeFactureForm : _closeForm;
      return _FactureFormWithBack(
        prefilledImmeubleId: _facturePrefilledImmeubleId,
        prefilledImmeubleName: _detailImmeuble?.name,
        onBack: onBack,
        onSaved: onBack,
      );
    }
    if (_showImmeubleForm) {
      return NouveauImmeublePage(
        immeuble: _editingImmeuble,
        startTour: _tourImmeuble,
        onSaved: _closeForm,
        onBack: _closeImmeubleForm,
        onAjouterChambre: _ajouterChambreApresImmeuble,
      );
    }
    if (_showChambreForm) {
      // Si la chambre est créée depuis le détail d'immeuble, on y revient
      // (en rechargeant les chambres) au lieu de fermer toute la vue.
      return CreerChambrePage(
        chambre: _editingChambre,
        prefilledImmeubleId: _chambrePrefilledImmeubleId,
        onSaved:
            _chambreFromDetail ? _returnToDetailReloadChambres : _closeForm,
        onBack:
            _chambreFromDetail ? _returnToDetailReloadChambres : _closeChambreForm,
        onOuvrirInventaire: _ouvrirInventaireApresChambre,
      );
    }
    if (_showEntrepriseConfig && _profile?.entrepriseId != null) {
      return EntrepriseConfigPage(entrepriseId: _profile!.entrepriseId!);
    }
    if (_showImmeubleDetail && _detailImmeuble != null) {
      return ImmeubleDetailPage(
        immeuble: _detailImmeuble!,
        chambres: _detailChambres,
        onModifierImmeuble: () => _openImmeubleEdition(_detailImmeuble!),
        onModifierChambre: _openChambreEdition,
        onAjouterChambre: () =>
            _openChambreCreationFromDetail(_detailImmeuble!.id),
        onSupprimerChambre: _deleteChambreFromDetail,
        onAjouterFacture: () =>
            _openFactureCreation(immeubleId: _detailImmeuble!.id),
        onBack: _closeImmeubleDetail,
      );
    }
    if (_section == _Section.vueGenerale) {
      return VueGeneralePage(
        onCompleterProfil: () => _changeSection(_Section.monProfil),
        onCreerImmeuble: () => _openImmeubleCreation(),
        onGererChambres: () => _changeSection(_Section.gestion),
        onAllerEtatsDesLieux: () => _changeSection(_Section.etatDesLieux),
        onOuvrirDiscussion: (id) =>
            _openSub(_Section.interactions, () => _openDemandeId = id),
        onAllerFinances: () => _openSub(_Section.finances, () => _finSub = 1),
        // Documentation › Baux (index 1) : c'est là que le bailleur signe.
        onAllerBaux: () => _openSub(_Section.documentation, () => _docSub = 1),
      );
    }
    if (_section == _Section.monProfil) return const MonProfilProprietairePage();
    if (_section == _Section.finances) {
      return FacturesListPage(
        key: ValueKey('fin$_finSub'),
        initialTab: _finSub,
        showTabBar: false,
        onAjouter: _openFactureCreation,
        onOuvrir: _openFacture,
        onAjouterRecette: _openRecetteCreation,
        onOuvrirProfil: () => _changeSection(_Section.monProfil),
      );
    }
    if (_section == _Section.agenda) return const AgendaPage();
    if (_section == _Section.fournisseurs) return const FournisseursPage();
    if (_section == _Section.etatDesLieux) {
      return EtatDesLieuxPage(
        key: ValueKey('edl$_edlSub'),
        initialTab: _edlSub,
        showTabBar: false,
      );
    }
    if (_section == _Section.documentation) {
      return DocumentationPage(
        key: ValueKey('doc$_docSub'),
        initialTab: _docSub,
        showTabBar: false,
        // Raccourcis de la « Vue générale » → passe par le sous-menu, pour que
        // la sélection de la sidebar suive.
        onNavigate: (i) => _openSub(_Section.documentation, () => _docSub = i),
      );
    }
    if (_section == _Section.interactions) {
      // La messagerie reste MONTÉE (Offstage) pendant la fiche d'annonce :
      // « Retour » retrouve la conversation, la recherche et les filtres tels
      // qu'on les a laissés (§9 : état préservé au retour).
      return Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: _detailChambreId != null,
            child: InteractionsPage(
              key: ValueKey('msg$_openDemandeId'),
              initialDemandeId: _openDemandeId,
              onVoirAnnonce: (id) => setState(() => _detailChambreId = id),
            ),
          ),
          if (_detailChambreId != null)
            ChambreDetailView(
              chambreId: _detailChambreId!,
              onBack: () => setState(() => _detailChambreId = null),
            ),
        ],
      );
    }

    // Section Gestion Immobilière — les onglets sont devenus des sous-menus de
    // la sidebar (Mes Propriétés / Mes Chambres / Inventaire). On garde le
    // TabController pour l'affichage (TabBarView sans TabBar).
    return TabBarView(
      controller: _gestionTabCtrl,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        MesImmeublesPage(
          onAjouter: _openImmeubleCreation,
          onModifier: _openImmeubleEdition,
          onVoirDetail: _openImmeubleDetail,
          onTourGuide: _askImmeubleTour,
        ),
        MesChambresPage(
          onModifier: _openChambreEdition,
          onCreerChambre: _openChambreCreation,
        ),
        InventairePage(
          key: ValueKey('inv$_invSeq'),
          initialShowForm: _invInitialImmeubleId != null,
          initialImmeubleId: _invInitialImmeubleId,
          initialChambreId: _invInitialChambreId,
        ),
        const LotsPage(),
      ],
    );
  }

  // ── Sidebar ────────────────────────────────────────────────────────────────

  List<NavEntry> _buildNavEntries(bool isNarrow) {
    void go(_Section s) {
      if (isNarrow) Navigator.of(context).pop();
      _requestSection(s);
    }

    void goGestionTab(int i) {
      if (isNarrow) Navigator.of(context).pop();
      _openGestionTab(i);
    }

    final inGestion = _section == _Section.gestion &&
        !_showImmeubleDetail &&
        !_showImmeubleForm &&
        !_showChambreForm;

    void goSub(_Section s, void Function() apply) {
      if (isNarrow) Navigator.of(context).pop();
      _openSub(s, apply);
    }

    return [
      NavEntry(
        icon: Icons.dashboard_outlined,
        label: 'Vue générale',
        selected: _section == _Section.vueGenerale,
        onTap: () => go(_Section.vueGenerale),
      ),
      NavEntry(
        icon: Icons.home_work_outlined,
        label: 'Gestion Immobilière',
        selected: _section == _Section.gestion,
        onTap: () => go(_Section.gestion),
        children: [
          NavChild(
            label: 'Mes Propriétés',
            selected: inGestion && _gestionTabCtrl.index == 0,
            onTap: () => goGestionTab(0),
          ),
          NavChild(
            label: 'Mes Chambres',
            selected: inGestion && _gestionTabCtrl.index == 1,
            onTap: () => goGestionTab(1),
          ),
          NavChild(
            label: 'Inventaire',
            selected: inGestion && _gestionTabCtrl.index == 2,
            onTap: () => goGestionTab(2),
          ),
          NavChild(
            label: 'Lots',
            selected: inGestion && _gestionTabCtrl.index == 3,
            onTap: () => goGestionTab(3),
          ),
        ],
      ),
      NavEntry(
        icon: Icons.calendar_month_outlined,
        label: 'Agenda',
        selected: _section == _Section.agenda,
        onTap: () => go(_Section.agenda),
      ),
      NavEntry(
        icon: Icons.store_outlined,
        label: 'Fournisseurs',
        selected: _section == _Section.fournisseurs,
        onTap: () => go(_Section.fournisseurs),
      ),
      NavEntry(
        icon: Icons.assignment_outlined,
        label: 'État des lieux',
        selected: _section == _Section.etatDesLieux,
        onTap: () => go(_Section.etatDesLieux),
        children: [
          NavChild(
            label: 'Vision générale',
            selected: _section == _Section.etatDesLieux && _edlSub == 0,
            onTap: () => goSub(_Section.etatDesLieux, () => _edlSub = 0),
          ),
          NavChild(
            label: 'Entrée',
            selected: _section == _Section.etatDesLieux && _edlSub == 1,
            onTap: () => goSub(_Section.etatDesLieux, () => _edlSub = 1),
          ),
          NavChild(
            label: 'Sortie',
            selected: _section == _Section.etatDesLieux && _edlSub == 2,
            onTap: () => goSub(_Section.etatDesLieux, () => _edlSub = 2),
          ),
          NavChild(
            label: 'Vétusté',
            selected: _section == _Section.etatDesLieux && _edlSub == 3,
            onTap: () => goSub(_Section.etatDesLieux, () => _edlSub = 3),
          ),
        ],
      ),
      NavEntry(
        icon: Icons.receipt_long_outlined,
        label: 'Finances',
        selected: _section == _Section.finances,
        onTap: () => go(_Section.finances),
        children: [
          NavChild(
            label: 'Vue générale',
            selected: _section == _Section.finances && _finSub == 0,
            onTap: () => goSub(_Section.finances, () => _finSub = 0),
          ),
          NavChild(
            label: 'Recettes',
            selected: _section == _Section.finances && _finSub == 1,
            onTap: () => goSub(_Section.finances, () => _finSub = 1),
          ),
          NavChild(
            label: 'Dépenses / Factures',
            selected: _section == _Section.finances && _finSub == 2,
            onTap: () => goSub(_Section.finances, () => _finSub = 2),
          ),
        ],
      ),
      NavEntry(
        icon: Icons.menu_book_outlined,
        label: 'Documentation',
        selected: _section == _Section.documentation,
        onTap: () => go(_Section.documentation),
        children: [
          NavChild(
            label: 'Vue générale',
            selected: _section == _Section.documentation && _docSub == 0,
            onTap: () => goSub(_Section.documentation, () => _docSub = 0),
          ),
          NavChild(
            label: 'Baux',
            selected: _section == _Section.documentation && _docSub == 1,
            onTap: () => goSub(_Section.documentation, () => _docSub = 1),
          ),
          NavChild(
            label: 'Ma signature',
            selected: _section == _Section.documentation && _docSub == 2,
            onTap: () => goSub(_Section.documentation, () => _docSub = 2),
          ),
          NavChild(
            label: 'Archives',
            selected: _section == _Section.documentation && _docSub == 3,
            onTap: () => goSub(_Section.documentation, () => _docSub = 3),
          ),
        ],
      ),
      NavEntry(
        icon: Icons.people_alt_outlined,
        label: 'Interactions',
        count: _interactionsBadge,
        selected: _section == _Section.interactions,
        onTap: () => go(_Section.interactions),
        children: [
          NavChild(
            label: 'Messages',
            selected: _section == _Section.interactions,
            count: _interactionsBadge,
            onTap: () => go(_Section.interactions),
          ),
        ],
      ),
      NavEntry(
        icon: Icons.person_outline,
        label: 'Mon Profil',
        selected: _section == _Section.monProfil,
        onTap: () => go(_Section.monProfil),
      ),
    ];
  }

  Widget _buildSidebar({required bool isNarrow}) {
    return AppNavSidebar(
      controller: _navCtrl,
      showToggleButton: !isNarrow,
      userEmail: AuthService.currentUser?.email,
      userTypeLabel: _profile?.typeDisplayLabel,
      searchController: _searchCtrl,
      entries: _buildNavEntries(isNarrow),
      footerBuilder: (ctx, extended) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Admin de groupe : accès à la configuration de son entreprise.
          if (_profile?.resolvedType == UserType.adminGroupe &&
              _profile?.entrepriseId != null)
            SidebarActionButton(
              extended: extended,
              icon: Icons.business_outlined,
              label: 'Configuration entreprise',
              onTap: () {
                if (isNarrow) Navigator.of(ctx).pop();
                setState(() {
                  _showEntrepriseConfig = true;
                  _showImmeubleForm = false;
                  _showImmeubleDetail = false;
                  _showChambreForm = false;
                  _showFactureForm = false;
                });
              },
            ),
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

  /// Titre de l'`AppBar` mobile : la section affichée.
  String get _sectionTitle => switch (_section) {
    _Section.vueGenerale => 'Vue générale',
    _Section.gestion => 'Gestion Immobilière',
    _Section.agenda => 'Agenda',
    _Section.finances => 'Finances',
    _Section.fournisseurs => 'Fournisseurs',
    _Section.etatDesLieux => 'État des lieux',
    _Section.documentation => 'Documentation',
    _Section.interactions => 'Interactions',
    _Section.monProfil => 'Mon Profil',
  };

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 800;
    final sidebar = _buildSidebar(isNarrow: isNarrow);
    // KeyedSubtree + GlobalKey stable : quand on passe drawer ↔ sidebar (resize),
    // le contenu (et son State, ex. un EDL en cours d'édition) est déplacé sans
    // être détruit → l'EDL ouvert n'est plus fermé sans prévenir.
    final content = KeyedSubtree(key: _contentKey, child: _buildContent());

    if (isNarrow) {
      return Scaffold(
        key: _scaffoldKey,
        drawer: sidebar,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.menu),
            tooltip: 'Ouvrir le menu',
            onPressed: () {
              if (!_navCtrl.extended) _navCtrl.setExtended(true);
              _scaffoldKey.currentState?.openDrawer();
            },
          ),
          // Titre = section courante (le menu mobile reste le `leading`).
          title: Text(_sectionTitle),
        ),
        body: content,
      );
    }

    return Scaffold(
      body: Row(
        children: [
          sidebar,
          Expanded(child: content),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Wrapper para nova factura com botão "voltar" no topo.
class _FactureFormWithBack extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onSaved;
  final int? prefilledImmeubleId;
  final String? prefilledImmeubleName;

  const _FactureFormWithBack({
    required this.onBack,
    required this.onSaved,
    this.prefilledImmeubleId,
    this.prefilledImmeubleName,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header (titre + Enregistrer/Fermer) rendu par NouvelleFacturePage.
        Expanded(
          child: NouvelleFacturePage(
            prefilledImmeubleId: prefilledImmeubleId,
            prefilledImmeubleName: prefilledImmeubleName,
            onSaved: onSaved,
            onClose: onBack,
          ),
        ),
      ],
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────

class _SearchResultsPage extends StatefulWidget {
  final String query;
  final void Function(ImmeublesModel, List<ChambreModel>) onVoirDetailImmeuble;
  final ValueChanged<ChambreModel> onModifierChambre;

  const _SearchResultsPage({
    required this.query,
    required this.onVoirDetailImmeuble,
    required this.onModifierChambre,
  });

  @override
  State<_SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<_SearchResultsPage> {
  late Future<_SearchData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_SearchData> _load() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return const _SearchData(immeubles: [], chambres: []);
    final immeubles = await ImmeublesDatasource.listByOwner(ownerId);
    final ids = immeubles.map((i) => i.id).toList();
    final chambres = await ChambresDatasource.listByImmeubles(ids);
    return _SearchData(immeubles: immeubles, chambres: chambres);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SearchData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final data =
            snapshot.data ?? const _SearchData(immeubles: [], chambres: []);
        final q = widget.query.toLowerCase();

        final immeubles = data.immeubles
            .where(
              (i) =>
                  i.name.toLowerCase().contains(q) ||
                  (i.address?.toLowerCase().contains(q) ?? false),
            )
            .toList();
        final chambres = data.chambres
            .where(
              (c) =>
                  c.roomName.toLowerCase().contains(q) ||
                  (c.description?.toLowerCase().contains(q) ?? false) ||
                  (c.immeubleName?.toLowerCase().contains(q) ?? false),
            )
            .toList();

        if (immeubles.isEmpty && chambres.isEmpty) {
          // Se tait si la section « Aide » a une réponse pour cette recherche.
          return SearchNoResultsNotice(query: widget.query);
        }

        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (immeubles.isNotEmpty) ...[
              Text(
                'Immeubles (${immeubles.length})',
                style: AppTypography.titleLg,
              ),
              const SizedBox(height: 8),
              ...immeubles.map(
                (i) => ListTile(
                  leading: const Icon(Icons.apartment),
                  title: Text(i.name),
                  subtitle: Text(i.address ?? i.type?.typeName ?? ''),
                  trailing: !i.isActive
                      ? const Chip(label: Text('Inactif'))
                      : null,
                  onTap: () => widget.onVoirDetailImmeuble(
                    i,
                    data.chambres.where((c) => c.immeubleId == i.id).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
            if (chambres.isNotEmpty) ...[
              Text(
                'Chambres (${chambres.length})',
                style: AppTypography.titleLg,
              ),
              const SizedBox(height: 8),
              ...chambres.map(
                (c) => ListTile(
                  leading: const Icon(Icons.bed_outlined),
                  title: Text(c.roomName),
                  subtitle: Text(c.immeubleName ?? ''),
                  trailing: !c.isActive
                      ? const Chip(label: Text('Inactif'))
                      : null,
                  onTap: () => widget.onModifierChambre(c),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SearchData {
  final List<ImmeublesModel> immeubles;
  final List<ChambreModel> chambres;
  const _SearchData({required this.immeubles, required this.chambres});
}
