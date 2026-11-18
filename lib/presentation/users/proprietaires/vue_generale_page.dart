import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/chambres.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/notifications.dart';
import 'package:habitafrance/data/datasources/recettes.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/data/models/bail_notifications.dart';
import 'package:habitafrance/data/models/chambre.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/notification_model.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/data/parcours_logic.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/inviter_locataire_dialog.dart';
import 'package:habitafrance/presentation/widgets/owner_finance_cards.dart';
import 'package:habitafrance/presentation/widgets/partial_load_banner.dart';
import 'package:habitafrance/presentation/widgets/permission_gate.dart';
import 'package:habitafrance/presentation/widgets/parcours_sections.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/widgets/notifications_panel.dart';
import 'package:habitafrance/presentation/widgets/bail_requirements_dialog.dart';
import 'package:habitafrance/presentation/widgets/readiness_checklist.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/signature_pad.dart';

class VueGeneralePage extends StatefulWidget {
  /// Liens de la checklist « Conditions pour louer » vers les sections.
  final VoidCallback? onCompleterProfil;
  final VoidCallback? onCreerImmeuble;
  final VoidCallback? onGererChambres;

  /// Lien vers la section « État des lieux » (depuis le bloc « Baux à signer »).
  final VoidCallback? onAllerEtatsDesLieux;

  /// Ouvre « Interactions › Messages » directement sur la discussion
  /// [demandeId] (clic sur une notification « Nouvelle demande de contact »).
  /// À brancher côté `ProprietaireProfilPage` : `MessagerieView.initialDemandeId`.
  final ValueChanged<int>? onOuvrirDiscussion;

  /// Ouvre « Finances » (clic sur « Échéances du bail créées »).
  final VoidCallback? onAllerFinances;

  /// Ouvre « Documentation › Baux » : la liste où le bailleur **signe** les
  /// baux acceptés par le locataire (et non la liste des états des lieux).
  final VoidCallback? onAllerBaux;

  const VueGeneralePage({
    super.key,
    this.onCompleterProfil,
    this.onCreerImmeuble,
    this.onGererChambres,
    this.onAllerEtatsDesLieux,
    this.onOuvrirDiscussion,
    this.onAllerFinances,
    this.onAllerBaux,
  });

  @override
  State<VueGeneralePage> createState() => _VueGeneralePageState();
}

class _VueGeneralePageState extends State<VueGeneralePage>
    with RealtimeRefreshMixin {
  late Future<_VueData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void onRealtimeChange() => _reload();

  /// Recharge le tableau de bord (aussi utilisé par « Réessayer »).
  void _reload() {
    final f = _load();
    setState(() {
      _future = f;
    });
  }

  /// Charge le tableau de bord.
  ///
  /// `refresh: true` partout **volontairement** : c'est la page d'atterrissage,
  /// on l'ouvre pour savoir où on en est. Servir un cache de 5 minutes y
  /// afficherait un résumé périmé — d'où l'ancien bouton « Actualiser », qui
  /// faisait faire à l'utilisateur le travail de l'app. Le bouton a disparu ;
  /// c'est l'ouverture de la page qui recharge.
  Future<_VueData> _load() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return _VueData.empty();

    final immeubles = await ImmeublesDatasource.listByOwner(
      ownerId,
      refresh: true,
    );
    final ids = immeubles.map((i) => i.id).toList();
    final chambres = ids.isEmpty
        ? <ChambreModel>[]
        : await ChambresDatasource.listByImmeubles(ids, refresh: true);

    // Notifications (lues ET non lues, 50 dernières) — inclut les nouvelles
    // demandes de contact (notify_nouvelle_demande). Les lues restent
    // consultables via « Voir les notifications lues » (NotificationsPanel).
    // Échec = on affiche le reste + un bandeau « Réessayer » (jamais un bloc
    // qui disparaît en silence : « Baux à signer » vide ≠ « rien à signer »).
    List<NotificationModel> notifs = [];
    var notifsFailed = false;
    try {
      notifs = await NotificationsDatasource.listForRecipient(refresh: true);
    } catch (e) {
      debugPrint('[VueGenerale] notifications : $e');
      notifsFailed = true;
    }

    // Baux en attente de la signature du propriétaire : EDL d'entrée éligibles,
    // acceptés par le locataire, mais que le bailleur n'a pas encore signés.
    List<EtatDesLieuxModel> bauxASigner = [];
    // Tous les EDL du propriétaire : alimentent aussi « Parcours des
    // locataires » (aucune lecture supplémentaire).
    List<EtatDesLieuxModel> allEdls = [];
    var edlsFailed = false;
    try {
      final edls = await EtatDesLieuxDatasource.listByProprietaire(
        ownerId,
        refresh: true,
      );
      allEdls = edls;
      bauxASigner = edls
          .where(
            (e) =>
                e.isBailEligible &&
                e.locataireAccepte &&
                !e.bailSignedBy('proprietaire'),
          )
          .toList();
    } catch (e) {
      debugPrint('[VueGenerale] états des lieux : $e');
      edlsFailed = true;
    }

    // Échéances (cartouches « En retard » / « À recevoir ce mois-ci ») : même
    // lecture, en cache, que Finances › Recettes — aucune requête de plus
    // quand on y passe ensuite.
    List<RecetteModel> recettes = [];
    var recettesFailed = false;
    try {
      recettes = await RecettesDatasource.listByOwner(ownerId, refresh: true);
    } catch (e) {
      debugPrint('[VueGenerale] échéances : $e');
      recettesFailed = true;
    }

    final profile = await AuthService.loadCurrentProfile();
    final signatureUrl = await SignaturesDatasource.getSavedUrl();

    return _VueData(
      immeubles: immeubles,
      chambres: chambres,
      notifications: notifs,
      bauxASigner: bauxASigner,
      allEdls: allEdls,
      profile: profile,
      hasSignature: signatureUrl != null,
      recettes: recettes,
      partialFailure: notifsFailed || edlsFailed || recettesFailed,
    );
  }

  /// Ouvre le pop-up de création de signature et l'enregistre comme signature
  /// par défaut, puis rafraîchit la checklist.
  Future<void> _createSignature() async {
    final res = await showSignatureDialog(context);
    if (res == null || !mounted) return;
    try {
      await SignaturesDatasource.saveUrl(res.url);
      final f = _load();
      setState(() {
        _future = f;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    }
  }

  Future<void> _markNotifRead(NotificationModel n) async {
    if (n.isRead) return;
    await NotificationsDatasource.markRead(n.id);
    final f = _load();
    setState(() {
      _future = f;
    });
  }

  /// Tap sur une notification : marque comme lue + ouvre le pop-up des
  /// documents requis du bail pour celles liées à un EDL.
  Future<void> _onNotifTap(NotificationModel n) async {
    await _markNotifRead(n);
    if (!mounted) return;
    // Nouvelle demande de contact → ouvre la discussion correspondante.
    if (n.type == 'nouvelle_demande') {
      if (n.demandeId != null && widget.onOuvrirDiscussion != null) {
        widget.onOuvrirDiscussion!(n.demandeId!);
      } else {
        _hint('Ouvrez « Interactions › Messages » pour répondre à cette demande.');
      }
      return;
    }
    // Bail à signer / bail signé → liste des états des lieux (le bail se
    // consulte et se signe depuis la fiche) ; échéances créées → Finances.
    switch (bailNotifTarget(n.type)) {
      case BailNotifTarget.edl:
        if (widget.onAllerEtatsDesLieux != null) {
          widget.onAllerEtatsDesLieux!();
        } else if (n.etatDeLieuxId != null) {
          await showBailRequirementsDialog(
            context,
            edlId: n.etatDeLieuxId!,
            asProprietaire: true,
          );
        }
        return;
      case BailNotifTarget.finances:
        if (widget.onAllerFinances != null) {
          widget.onAllerFinances!();
        } else {
          _hint('Retrouvez les échéances dans « Finances ».');
        }
        return;
      case BailNotifTarget.none:
        break;
    }
    if (!mounted) return;
    const bailTypes = {
      'bail_garant_requis',
      'bail_remplissage',
      'edl_a_signer',
      'edl_accepte',
    };
    if (n.etatDeLieuxId != null && bailTypes.contains(n.type)) {
      await showBailRequirementsDialog(
        context,
        edlId: n.etatDeLieuxId!,
        asProprietaire: true,
      );
      if (mounted) {
        final f = _load();
        setState(() {
          _future = f;
        });
      }
    }
  }

  void _hint(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _markAllNotifsRead() async {
    await NotificationsDatasource.markAllRead();
    final f = _load();
    setState(() {
      _future = f;
    });
  }

  /// Destination d'une étape de la frise « du contact au bail ».
  void _onParcoursAction(ParcoursAction a) {
    switch (a.kind) {
      case ParcoursActionKind.openEdl:
        widget.onAllerEtatsDesLieux?.call();
      case ParcoursActionKind.openFinances:
        widget.onAllerFinances?.call();
      case ParcoursActionKind.openDiscussion:
        if (a.demandeId != null) widget.onOuvrirDiscussion?.call(a.demandeId!);
      case ParcoursActionKind.openSearch:
      case ParcoursActionKind.none:
        break;
    }
  }

  /// Conditions « prêt à louer » du propriétaire.
  List<ChecklistItem> _checklistItems(_VueData data) {
    final p = data.profile;
    final profilComplet =
        (p?.fullName?.trim().isNotEmpty ?? false) &&
        (p?.phone?.trim().isNotEmpty ?? false);
    return [
      ChecklistItem(
        label: 'Compléter mon profil',
        hint: 'Nom et téléphone',
        done: profilComplet,
        actionLabel: 'Compléter',
        onAction: widget.onCompleterProfil,
      ),
      // Le bail doit identifier les parties, adresse comprise : obligatoire.
      ChecklistItem(
        label: 'Renseigner mon adresse',
        hint: 'Obligatoire pour louer : elle figure dans le bail',
        done: p?.hasAdresse ?? false,
        actionLabel: 'Renseigner',
        onAction: widget.onCompleterProfil,
      ),
      ChecklistItem(
        label: 'Enregistrer ma signature électronique',
        hint: 'Nécessaire pour finaliser les états des lieux et baux',
        done: data.hasSignature,
        actionLabel: 'Créer ma signature',
        onAction: _createSignature,
      ),
      ChecklistItem(
        label: 'Créer au moins un immeuble',
        hint: 'Votre bien à louer',
        done: data.immeubles.isNotEmpty,
        actionLabel: 'Ajouter un immeuble',
        onAction: widget.onCreerImmeuble,
      ),
      ChecklistItem(
        label: 'Créer au moins une chambre',
        hint: 'L\'unité louée (chambre ou logement)',
        done: data.chambres.isNotEmpty,
        actionLabel: 'Gérer les chambres',
        onAction: widget.onGererChambres,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Barre standard du système — même gabarit que « Mes Propriétés ».
        AppTopBar(
          title: 'Vue générale',
          subtitle: 'Résumé de votre patrimoine immobilier.',
          // Raccourci « Inviter un locataire » : on n'a plus besoin d'ouvrir un
          // état des lieux pour inviter quelqu'un (audit M23).
          trailing: PermissionGate(
            permission: Perm.locatairesInvite,
            child: AppButton.primary(
              key: const Key('vue_generale_inviter_locataire'),
              label: 'Inviter un locataire',
              icon: Icons.person_add_outlined,
              size: AppButtonSize.compact,
              onPressed: () => showInviterLocataireDialog(context),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: FutureBuilder<_VueData>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    error: snapshot.error!,
                    onRetry: _reload,
                  );
                }
                final data = snapshot.data!;
                return SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data.partialFailure) ...[
                        PartialLoadBanner(onRetry: _reload),
                        const SizedBox(height: AppSpacing.lg),
                      ],
                      ReadinessChecklist(items: _checklistItems(data)),
                      const SizedBox(height: AppSpacing.xl),
                      _StatCards(
                        immeubles: data.immeubles,
                        chambres: data.chambres,
                      ),
                      if (data.recettes.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        OwnerFinanceCards(
                          recettes: data.recettes,
                          onVoirRecettes: widget.onAllerFinances,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xl),
                      // Frise « du contact au bail » par contrat + suivi
                      // post-signature (la section s'efface si rien à suivre).
                      ParcoursLocatairesSection(
                        edls: data.allEdls,
                        onAction: _onParcoursAction,
                      ),
                      if (data.bauxASigner.isNotEmpty) ...[
                        _BauxASignerSection(
                          baux: data.bauxASigner,
                          // Un bail se signe dans Documentation › Baux ; repli
                          // sur les EDL si la coquille ne fournit pas le lien.
                          onAller:
                              widget.onAllerBaux ?? widget.onAllerEtatsDesLieux,
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                      if (data.notifications.isNotEmpty) ...[
                        NotificationsPanel(
                          notifications: data.notifications,
                          onTap: _onNotifTap,
                          onMarkAllRead: _markAllNotifsRead,
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _StatCards extends StatelessWidget {
  final List<ImmeublesModel> immeubles;
  final List<ChambreModel> chambres;

  const _StatCards({required this.immeubles, required this.chambres});

  @override
  Widget build(BuildContext context) {
    final louees = chambres.where((c) => c.estLoue).length;
    final disponibles = chambres.where((c) => !c.estLoue && c.isActive).length;

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        _StatCard(
          icon: Icons.apartment_outlined,
          label: 'Immeubles',
          value: '${immeubles.length}',
          color: AppColors.primary,
        ),
        _StatCard(
          icon: Icons.bed_outlined,
          label: 'Chambres',
          value: '${chambres.length}',
          color: AppColors.secondary,
        ),
        _StatCard(
          icon: Icons.key_outlined,
          label: 'Louées',
          value: '$louees',
          color: AppColors.tertiary,
        ),
        _StatCard(
          icon: Icons.lock_open_outlined,
          label: 'Disponibles',
          value: '$disponibles',
          color: AppColors.primary,
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 160,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderLg,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: AppSpacing.sm),
          Text(value, style: AppTypography.headlineMd.copyWith(color: color)),
          Text(
            label,
            style: AppTypography.labelMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Bloc « Baux à signer » : baux acceptés par le locataire en attente de la
/// signature du bailleur. Carte cliquable → Documentation › Baux.
class _BauxASignerSection extends StatelessWidget {
  final List<EtatDesLieuxModel> baux;
  final VoidCallback? onAller;
  const _BauxASignerSection({required this.baux, this.onAller});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.draw_outlined, size: 20, color: AppColors.secondary),
            const SizedBox(width: AppSpacing.sm),
            Text('Baux à signer', style: AppTypography.titleLg),
            const SizedBox(width: AppSpacing.sm),
            Chip(
              label: Text('${baux.length}'),
              visualDensity: VisualDensity.compact,
            ),
            const Spacer(),
            if (onAller != null)
              TextButton.icon(
                key: const Key('baux_a_signer_voir_tout'),
                onPressed: onAller,
                label: const Text('Voir tout'),
                icon: const Icon(Icons.arrow_forward, size: 16),
                iconAlignment: IconAlignment.end,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final e in baux)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Material(
              color: AppColors.secondaryContainer,
              borderRadius: AppRadius.borderMd,
              child: InkWell(
                onTap: onAller,
                borderRadius: AppRadius.borderMd,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 20,
                        color: scheme.onSurface,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.locataireNom ?? 'Locataire',
                              style: AppTypography.bodyLg.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${e.immeubleNom ?? 'Bien'} — en attente de votre signature',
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
                      const Icon(Icons.chevron_right, size: 20),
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

class _VueData {
  final List<ImmeublesModel> immeubles;
  final List<ChambreModel> chambres;
  final List<NotificationModel> notifications;
  final List<EtatDesLieuxModel> bauxASigner;
  final List<EtatDesLieuxModel> allEdls;
  final UsersClient? profile;
  final bool hasSignature;
  final List<RecetteModel> recettes;

  /// Une lecture secondaire (EDL, notifications, échéances) a échoué : le
  /// reste s'affiche, avec un bandeau « Réessayer ».
  final bool partialFailure;

  const _VueData({
    required this.immeubles,
    required this.chambres,
    this.notifications = const [],
    this.bauxASigner = const [],
    this.allEdls = const [],
    this.profile,
    this.hasSignature = false,
    this.recettes = const [],
    this.partialFailure = false,
  });

  factory _VueData.empty() => const _VueData(immeubles: [], chambres: []);
}
