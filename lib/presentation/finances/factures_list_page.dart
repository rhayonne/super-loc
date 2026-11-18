import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/factures.dart';
import 'package:habitafrance/data/datasources/recettes.dart';
import 'package:habitafrance/data/models/facture.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/finances/finances_summary.dart';
import 'package:habitafrance/presentation/finances/nouvelle_facture_page.dart';
import 'package:habitafrance/presentation/finances/quittance_adresse_gate.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/widgets/permission_gate.dart';
import 'package:habitafrance/presentation/widgets/app_list_search_field.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';
import 'package:habitafrance/presentation/widgets/recette_nature_badge.dart';
import 'package:habitafrance/presentation/widgets/recette_row_widgets.dart';
import 'package:habitafrance/presentation/widgets/recette_paiement_dialog.dart';
import 'package:habitafrance/presentation/widgets/recette_selection.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/theme/app_tab_bar.dart';

class FacturesListPage extends StatefulWidget {
  final VoidCallback onAjouter;
  final void Function(FactureModel, {required bool readOnly}) onOuvrir;
  final VoidCallback onAjouterRecette;

  /// Va à « Mon Profil » (adresse du bailleur obligatoire sur une quittance).
  final VoidCallback? onOuvrirProfil;

  final int initialTab;
  final bool showTabBar;

  const FacturesListPage({
    super.key,
    required this.onAjouter,
    required this.onOuvrir,
    required this.onAjouterRecette,
    this.onOuvrirProfil,
    this.initialTab = 0,
    this.showTabBar = true,
  });

  @override
  State<FacturesListPage> createState() => _FacturesListPageState();
}

class _FacturesListPageState extends State<FacturesListPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  late Future<List<FactureModel>> _future;
  late Future<List<RecetteModel>> _futureRecettes;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
        length: 3, vsync: this, initialIndex: widget.initialTab);
    _future = _load();
    _futureRecettes = _loadRecettes();
    _searchCtrl.addListener(
      () => setState(() => _query = _searchCtrl.text.toLowerCase()),
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<List<FactureModel>> _load() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return [];
    return FacturesDatasource.listByOwner(ownerId);
  }

  Future<List<RecetteModel>> _loadRecettes() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return [];
    return RecettesDatasource.listByOwner(ownerId);
  }

  Future<void> _refreshRecettes() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return;
    final f = RecettesDatasource.listByOwner(ownerId, refresh: true);
    setState(() { _futureRecettes = f; });
  }

  List<FactureModel> _filter(List<FactureModel> all) {
    if (_query.isEmpty) return all;
    return all.where((f) {
      return (f.immeubleName ?? '').toLowerCase().contains(_query) ||
          (f.codeFacture ?? '').toLowerCase().contains(_query) ||
          f.fournisseur.toLowerCase().contains(_query) ||
          f.typeFacture.toLowerCase().contains(_query) ||
          f.statut.toLowerCase().contains(_query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Barra de abas (masquée si pilotée par les sous-menus) ─────────
        if (widget.showTabBar) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            child: AppTabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Vue générale'),
                Tab(text: 'Recettes'),
                Tab(text: 'Dépenses / Factures'),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
        // ── Conteúdo das abas ───────────────────────────────────────────
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            // Pas de balayage du contenu (changement d'onglet au tap seul).
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildVisionGeneraleTab(),
              _buildRecettesTab(),
              _buildFacturesTab(),
            ],
          ),
        ),
      ],
    );
  }

  // ── Aba 1 : Vision générale ─────────────────────────────────────────────────

  Widget _buildVisionGeneraleTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppTopBar(title: 'Vue générale'),
        Expanded(
          child: FutureBuilder<List<RecetteModel>>(
            future: _futureRecettes,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(child: Text('Erreur : ${snap.error}'));
              }
              return FinancesVisionGenerale(recettes: snap.data ?? []);
            },
          ),
        ),
      ],
    );
  }

  // ── Aba 2 : Factures ────────────────────────────────────────────────────────

  Widget _buildFacturesTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTopBar(
          title: 'Dépenses / Factures',
          trailing: PermissionGate(
            permission: Perm.facturesCreate,
            child: FilledButton.icon(
              onPressed: widget.onAjouter,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ajouter une facture'),
            ),
          ),
        ),
        AppListSearchField(
          hint: 'Rechercher par immeuble, fournisseur, N° facture…',
          controller: _searchCtrl,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          onChanged: (_) {},
        ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<FactureModel>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(child: Text('Erreur : ${snap.error}'));
                  }
                  final all = snap.data ?? [];
                  if (all.isEmpty) {
                    return _EmptyState(onAjouter: widget.onAjouter);
                  }
                  final filtered = _filter(all);
                  if (filtered.isEmpty) {
                    return Center(
                      child: Text(
                        'Aucun résultat pour "$_query".',
                        style: AppTypography.bodyMd.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return _FacturesTable(
                    factures: filtered,
                    onVoir: (f) => widget.onOuvrir(f, readOnly: true),
                    onModifier: (f) => widget.onOuvrir(f, readOnly: false),
                  );
                },
              ),
            ),
          ],
        );
  }

  // ── Aba 2 : Recettes ────────────────────────────────────────────────────────

  Widget _buildRecettesTab() {
    return FutureBuilder<List<RecetteModel>>(
      future: _futureRecettes,
      builder: (context, snap) {
        // Spinner seulement au PREMIER chargement : pendant un rafraîchissement
        // (après « Marquer reçu »…) FutureBuilder garde les données précédentes ;
        // démonter l'onglet effaçait la recherche, les filtres et le tri.
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(child: Text('Erreur : ${snap.error}'));
        }
        final all = snap.data ?? [];
        return RecettesTab(
          recettes: all,
          onAjouter: widget.onAjouterRecette,
          onRefresh: _refreshRecettes,
          onOuvrirProfil: widget.onOuvrirProfil,
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Aba Vue générale — prochaines échéances / total / retard / reçu (ticket W4-5)
// ─────────────────────────────────────────────────────────────────────────────

/// Résumé des recettes. Public uniquement pour les tests de widget
/// (`test/presentation/finances_vue_generale_test.dart`) ; [today] injectable.
///
/// Les quatre cartes sont **toujours affichées**, même à 0 € : un tableau vide
/// ne dit pas si « rien n'est dû » ou « rien n'est chargé », le sous-texte le dit.
@visibleForTesting
class FinancesVisionGenerale extends StatelessWidget {
  final List<RecetteModel> recettes;
  final DateTime? today;
  const FinancesVisionGenerale({super.key, required this.recettes, this.today});

  static final _currFmt =
      NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2);

  static String _plural(int n, String un, String plusieurs) =>
      n == 1 ? '1 $un' : '$n $plusieurs';

  static String _dont(double depot) => depot > 0
      ? ' · dont dépôt de garantie ${_currFmt.format(depot)}'
      : '';

  @override
  Widget build(BuildContext context) {
    final now = today ?? DateTime.now();
    final s = FinancesSummary.compute(recettes, today: now);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              _StatCard(
                key: const Key('carte_prochaines'),
                label: 'Prochaines échéances ($kProchainesEcheancesJours jours)',
                amount: s.prochaines,
                color: AppColors.primary,
                icon: Icons.event_outlined,
                detail: s.prochainesCount == 0
                    ? 'Aucune échéance à recevoir d\'ici le '
                        '${quittanceDate(s.horizon)}.'
                    : '${_plural(s.prochainesCount, 'échéance', 'échéances')} '
                        'd\'ici le ${quittanceDate(s.horizon)}'
                        '${_dont(s.prochainesDepot)}',
              ),
              _StatCard(
                key: const Key('carte_total'),
                label: 'Total à recevoir',
                amount: s.total,
                color: AppColors.tertiary,
                icon: Icons.account_balance_wallet_outlined,
                detail: s.totalCount == 0
                    ? 'Rien à recevoir : les échéances apparaissent à la '
                        'signature du bail par les deux parties.'
                    : '${_plural(s.totalCount, 'échéance restante', 'échéances restantes')} '
                        'sur l\'ensemble du bail${_dont(s.totalDepot)}',
              ),
              _StatCard(
                key: const Key('carte_retard'),
                label: 'En retard',
                amount: s.enRetard,
                color: AppColors.error,
                icon: Icons.warning_amber_outlined,
                detail: s.enRetardCount == 0
                    ? 'Aucun retard : toutes les échéances échues sont réglées.'
                    : '${_plural(s.enRetardCount, 'échéance échue non réglée', 'échéances échues non réglées')}'
                        '${_dont(s.enRetardDepot)}',
              ),
              _StatCard(
                key: const Key('carte_recu'),
                label: 'Reçu ce mois-ci',
                amount: s.recuCeMois,
                color: AppColors.success,
                icon: Icons.check_circle_outline,
                detail: s.recuCeMoisCount == 0
                    ? 'Aucun paiement reçu en ${quittanceMoisLabel(now)}.'
                    : '${_plural(s.recuCeMoisCount, 'paiement reçu', 'paiements reçus')} '
                        'en ${quittanceMoisLabel(now)}',
              ),
              if (s.aPayerCount > 0)
                _StatCard(
                  key: const Key('carte_a_payer'),
                  label: 'À payer (remboursements)',
                  amount: s.aPayer,
                  color: AppColors.secondary,
                  icon: Icons.undo,
                  detail: _plural(
                      s.aPayerCount, 'remboursement à effectuer', 'remboursements à effectuer'),
                ),
            ],
          ),
          if (recettes.isEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Aucune recette enregistrée pour le moment. Les échéances '
              '(dépôt de garantie et loyers) sont créées quand le locataire et '
              'vous avez signé le bail.',
              key: const Key('vue_generale_vide'),
              style: AppTypography.bodyMd
                  .copyWith(color: AppColors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final double amount;
  final String detail;
  final Color color;
  final IconData icon;

  const _StatCard({
    super.key,
    required this.label,
    required this.amount,
    required this.detail,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        border: Border.all(color: AppColors.outlineVariant),
        borderRadius: AppRadius.borderMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: AppSpacing.xs),
              // Libellé COMPLET : plusieurs lignes plutôt qu'une troncature.
              Expanded(
                child: Text(label,
                    style: AppTypography.labelMd
                        .copyWith(color: AppColors.onSurfaceVariant)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            FinancesVisionGenerale._currFmt.format(amount),
            style: AppTypography.titleLg
                .copyWith(color: color, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            style: AppTypography.labelSm
                .copyWith(color: AppColors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Aba Recettes
// ─────────────────────────────────────────────────────────────────────────────

/// Onglet « Recettes » du propriétaire. Public uniquement pour les tests de
/// widget (`test/presentation/recettes_tab_test.dart`).
@visibleForTesting
class RecettesTab extends StatefulWidget {
  final List<RecetteModel> recettes;
  final VoidCallback onAjouter;
  final Future<void> Function() onRefresh;

  /// Va à « Mon Profil » (adresse du bailleur : mention obligatoire d'une
  /// quittance — voir `openQuittanceBailleur`).
  final VoidCallback? onOuvrirProfil;

  const RecettesTab({
    super.key,
    required this.recettes,
    required this.onAjouter,
    required this.onRefresh,
    this.onOuvrirProfil,
  });

  @override
  State<RecettesTab> createState() => _RecettesTabState();
}

class _RecettesTabState extends State<RecettesTab> {
  RecetteFilter _filter = const RecetteFilter();
  RecetteSortField _sortField = RecetteSortField.echeance;
  bool _sortAsc = true;
  int? _busyId;

  /// Recettes dont le locataire a déjà été prévenu pendant cette session.
  final Set<int> _notifiedIds = {};
  final _searchCtrl = TextEditingController();

  static final _currFmt =
      NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2);

  /// Sous ce seuil (largeur réelle du composant) : cartes au lieu du tableau.
  /// 9 colonnes : voir [AppBreakpoints.recettesTableToCards] (W4-14).
  static const double _cardsBreakpoint = AppBreakpoints.recettesTableToCards;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      final q = _searchCtrl.text.toLowerCase();
      if (q != _filter.query) setState(() => _filter = _filter.copyWith(query: q));
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ── Actions (dialogue → écriture → rafraîchissement → snackbar « Annuler ») ─

  /// Exécute [action] puis propose d'annuler ([undo]) dans un snackbar. La
  /// recherche, les filtres et le tri sont conservés (cet état vit ici, et le
  /// parent ne démonte plus l'onglet pendant le rechargement).
  Future<void> _runWithUndo(
    RecetteModel r, {
    required Future<void> Function() action,
    required Future<void> Function() undo,
    required String message,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = r.id);
    try {
      await action();
      await widget.onRefresh();
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('Échec de l\'enregistrement : $e'),
        backgroundColor: AppColors.error,
      ));
      return;
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () async {
            try {
              await undo();
              if (mounted) await widget.onRefresh();
            } catch (e) {
              messenger.showSnackBar(SnackBar(
                content: Text('Annulation impossible : $e'),
                backgroundColor: AppColors.error,
              ));
            }
          },
        ),
      ));
  }

  Future<void> _restore(RecetteModel r) => RecettesDatasource.restorePaymentState(
        r.id,
        statut: r.statut,
        datePaiement: r.datePaiement,
        modePaiement: r.modePaiement,
        montantRecu: r.montantRecu,
      );

  Future<void> _markPaid(RecetteModel r) async {
    final input = await showRecettePaiementDialog(context, r);
    if (input == null || !mounted) return;
    final upd = computePaiementUpdate(r, input);
    final verbe = r.isRemboursement ? 'Payé' : 'Reçu';
    await _runWithUndo(
      r,
      action: () => RecettesDatasource.recordPayment(
        r.id,
        statut: upd.statut,
        datePaiement: upd.date,
        modePaiement: upd.mode,
        montantRecuTotal: upd.montantRecuTotal,
      ),
      undo: () => _restore(r),
      message: '${upd.solde ? verbe : 'Acompte enregistré'} : '
          '${_currFmt.format(input.montant)} le '
          '${DateFormat('dd/MM/yyyy').format(input.date)} '
          '(${kModesPaiement[input.mode]}) — ${r.libelle}',
    );
  }

  Future<void> _markUnpaid(RecetteModel r) => _runWithUndo(
        r,
        action: () => RecettesDatasource.markUnpaid(r.id),
        undo: () => _restore(r),
        message: 'Paiement annulé — ${r.libelle}',
      );

  Future<void> _markLate(RecetteModel r) => _runWithUndo(
        r,
        action: () => RecettesDatasource.markLate(r.id),
        undo: () => _restore(r),
        message: 'Marqué en retard — ${r.libelle}',
      );

  void _sortBy(RecetteSortField f, bool asc) =>
      setState(() {
        _sortField = f;
        _sortAsc = asc;
      });

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    // Les cartes se calculent sur la SÉLECTION (recherche + locataire +
    // chambre + période), jamais sur la liste entière ; le filtre de statut
    // (cartes cliquables) ne s'applique qu'au tableau.
    final selection = _filter.selection(widget.recettes, today);
    final totals = computeRecetteTotals(selection, today);
    final rows = sortRecettes(
      selection.where(
          (r) => _filter.statut == null || r.statut == _filter.statut),
      field: _sortField,
      ascending: _sortAsc,
    );
    final locOpts = locataireOptions(widget.recettes);
    final chOpts = chambreOptions(widget.recettes);
    final mois = DateFormat('MMMM yyyy', 'fr_FR').format(today);

    void toggleStatut(String s) => setState(() => _filter =
        _filter.copyWith(statut: _filter.statut == s ? null : s));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTopBar(
          title: 'Recettes',
          trailing: PermissionGate(
            permission: Perm.facturesCreate,
            child: FilledButton.icon(
              onPressed: widget.onAjouter,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ajouter'),
            ),
          ),
        ),
        AppListSearchField(
          hint: 'Rechercher par bien, locataire, nature, note…',
          controller: _searchCtrl,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            0,
          ),
          onChanged: (_) {},
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Filtres ───────────────────────────────────────────────
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (locOpts.length > 1)
                      _FilterDropdown<String>(
                        keyName: 'filtre_locataire',
                        hint: 'Tous les locataires',
                        value: _filter.locataireId,
                        items: {for (final o in locOpts) o.id: o.label},
                        onChanged: (v) => setState(
                            () => _filter = _filter.copyWith(locataireId: v)),
                      ),
                    if (chOpts.length > 1)
                      _FilterDropdown<int>(
                        keyName: 'filtre_chambre',
                        hint: 'Toutes les chambres',
                        value: _filter.chambreId,
                        items: {for (final o in chOpts) o.id: o.label},
                        onChanged: (v) => setState(
                            () => _filter = _filter.copyWith(chambreId: v)),
                      ),
                    _FilterDropdown<RecettePeriode>(
                      keyName: 'filtre_periode',
                      hint: RecettePeriode.toutes.label,
                      value: _filter.periode == RecettePeriode.toutes
                          ? null
                          : _filter.periode,
                      items: {
                        for (final p in RecettePeriode.values)
                          if (p != RecettePeriode.toutes) p: p.label
                      },
                      onChanged: (v) => setState(() => _filter =
                          _filter.copyWith(
                              periode: v ?? RecettePeriode.toutes)),
                    ),
                    if (_filter.isActive)
                      TextButton.icon(
                        key: const Key('filtres_reset'),
                        onPressed: () => setState(() {
                          _searchCtrl.clear();
                          _filter = const RecetteFilter();
                        }),
                        icon: const Icon(Icons.filter_alt_off_outlined,
                            size: 18),
                        label: const Text('Réinitialiser les filtres'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // ── Résumé financier (sur la sélection) ───────────────────
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _SummaryChip(
                      label: 'Total à recevoir (bail)',
                      amount: totals.aRecevoir,
                      caption: _captionARecevoir(totals),
                      color: AppColors.primary,
                      selected: _filter.statut == 'a_recevoir',
                      onTap: () => toggleStatut('a_recevoir'),
                    ),
                    _SummaryChip(
                      label: 'Échéance du mois',
                      amount: totals.echeanceMois,
                      caption: '${_plural(totals.echeanceMoisCount, 'échéance')} · $mois',
                      color: AppColors.secondary,
                      selected: _filter.periode == RecettePeriode.ceMois,
                      onTap: () => setState(() => _filter = _filter.copyWith(
                          periode: _filter.periode == RecettePeriode.ceMois
                              ? RecettePeriode.toutes
                              : RecettePeriode.ceMois)),
                    ),
                    _SummaryChip(
                      label: 'Reçu',
                      amount: totals.recu,
                      caption: _plural(totals.recuCount, 'ligne'),
                      color: AppColors.tertiary,
                      selected: _filter.statut == 'recu',
                      onTap: () => toggleStatut('recu'),
                    ),
                    _SummaryChip(
                      label: 'En retard',
                      amount: totals.enRetard,
                      caption: _plural(totals.enRetardCount, 'ligne'),
                      color: AppColors.error,
                      selected: _filter.statut == 'en_retard',
                      onTap: () => toggleStatut('en_retard'),
                    ),
                    if (totals.aPayer > 0)
                      _SummaryChip(
                        label: 'À payer (remboursements)',
                        amount: totals.aPayer,
                        caption: _plural(totals.aPayerCount, 'ligne'),
                        color: AppColors.secondary,
                        selected: false,
                        onTap: null,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                // ── Liste ─────────────────────────────────────────────────
                Expanded(
                  child: rows.isEmpty
                      ? _buildEmpty()
                      : LayoutBuilder(
                          builder: (ctx, constraints) =>
                              constraints.maxWidth < _cardsBreakpoint
                                  ? _buildCards(rows)
                                  : _buildTable(rows, constraints.maxWidth),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _plural(int n, String mot) =>
      n == 1 ? '1 $mot' : '$n ${mot}s';

  static String _captionARecevoir(RecetteTotals t) {
    final base = _plural(t.aRecevoirCount, 'échéance');
    return t.aRecevoirDepot > 0
        ? '$base · dont dépôt ${_currFmt.format(t.aRecevoirDepot)}'
        : base;
  }

  Widget _buildEmpty() {
    final none = widget.recettes.isEmpty;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.payments_outlined, size: 56, color: AppColors.outline),
            const SizedBox(height: AppSpacing.md),
            Text(
              none
                  ? 'Aucune recette enregistrée.'
                  : 'Aucune recette pour ces filtres.',
              style: AppTypography.bodyMd
                  .copyWith(color: AppColors.onSurfaceVariant),
            ),
            if (none) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Les échéances apparaissent quand le locataire et vous avez '
                'signé le bail (dépôt de garantie + loyers).',
                key: const Key('recettes_empty_hint'),
                style: AppTypography.labelSm
                    .copyWith(color: AppColors.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── Tableau (≥ 1300 px) ────────────────────────────────────────────────────

  Widget _buildTable(List<RecetteModel> rows, double maxWidth) {
    const fields = [
      RecetteSortField.echeance,
      RecetteSortField.nature,
      null, // Libellé : pas de tri propre (suit l'échéance)
      RecetteSortField.bien,
      RecetteSortField.locataire,
      RecetteSortField.montant,
      RecetteSortField.statut,
      RecetteSortField.paiement,
      null, // Actions
    ];
    final sortIdx = fields.indexOf(_sortField);
    DataColumn col(String label, int i, {bool numeric = false}) => DataColumn(
          label: Text(label),
          numeric: numeric,
          onSort: fields[i] == null
              ? null
              : (_, asc) => _sortBy(fields[i]!, asc),
        );
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: maxWidth),
          child: DataTable(
            columnSpacing: AppSpacing.lg,
            sortColumnIndex: sortIdx < 0 ? null : sortIdx,
            sortAscending: _sortAsc,
            headingRowColor:
                WidgetStateProperty.all(AppColors.surfaceContainerLow),
            columns: [
              col('Échéance', 0),
              col('Nature', 1),
              col('Libellé', 2),
              col('Bien', 3),
              col('Locataire', 4),
              col('Montant (€)', 5, numeric: true),
              col('Statut', 6),
              col('Réception', 7),
              col('Actions', 8),
            ],
            rows: [
              for (final r in rows)
                DataRow(cells: [
                  DataCell(Text(r.echeanceLabel, style: AppTypography.dataMd)),
                  DataCell(RecetteNatureBadge(nature: r.nature)),
                  DataCell(Text(r.libelle, style: AppTypography.bodyMd)),
                  DataCell(Text(r.lieuLabel,
                      style: AppTypography.bodyMd,
                      overflow: TextOverflow.ellipsis)),
                  DataCell(Text(r.locataireNom ?? '—',
                      style: AppTypography.bodyMd,
                      overflow: TextOverflow.ellipsis)),
                  DataCell(RecetteMontantCell(recette: r, align: CrossAxisAlignment.end)),
                  DataCell(RecetteStatutBadge(recette: r)),
                  DataCell(RecetteReceptionText(recette: r)),
                  DataCell(_actions(r)),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  // ── Cartes (< 1300 px) ─────────────────────────────────────────────────────

  Widget _buildCards(List<RecetteModel> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FilterDropdown<RecetteSortField>(
              keyName: 'tri_cartes',
              hint: 'Trier',
              value: _sortField,
              allowClear: false,
              items: const {
                RecetteSortField.echeance: 'Trier : échéance',
                RecetteSortField.nature: 'Trier : nature',
                RecetteSortField.bien: 'Trier : bien',
                RecetteSortField.locataire: 'Trier : locataire',
                RecetteSortField.montant: 'Trier : montant',
                RecetteSortField.statut: 'Trier : statut',
                RecetteSortField.paiement: 'Trier : réception',
              },
              onChanged: (v) =>
                  _sortBy(v ?? RecetteSortField.echeance, _sortAsc),
            ),
            IconButton(
              key: const Key('tri_sens'),
              tooltip: _sortAsc ? 'Ordre croissant' : 'Ordre décroissant',
              icon: Icon(
                  _sortAsc ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 18),
              onPressed: () => _sortBy(_sortField, !_sortAsc),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (_, i) => RecetteCard(
              recette: rows[i],
              actions: _actions(rows[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions(RecetteModel r) {
    if (_busyId == r.id) {
      return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2));
    }
    final kind = quittanceKindOf(r);
    final menu = _ActionMenu(
      recette: r,
      onMarkPaid: () => _markPaid(r),
      onMarkUnpaid: () => _markUnpaid(r),
      onMarkLate: () => _markLate(r),
      onNotifier: kind == null ? null : () => _prevenirLocataire(r, kind),
    );
    if (kind == null) return menu;
    // « Quittance » (loyer soldé) ou « Reçu » (dépôt / paiement partiel) : le
    // bouton Document standard, à côté du menu ⋮.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DocumentPdfButton(
          label: quittanceButtonLabel(kind),
          onPressed: () => openQuittanceBailleur(
            context,
            r,
            onOuvrirProfil: widget.onOuvrirProfil,
          ),
        ),
        menu,
      ],
    );
  }

  /// Notification in-app « Votre quittance est disponible » (RPC serveur : le
  /// destinataire vient de la ligne, pas d'ici).
  Future<void> _prevenirLocataire(RecetteModel r, QuittanceKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    // Un seul message à la fois : le nouveau remplace l'ancien (le « Reçu : … »
    // précédent ne doit pas masquer le retour de cette action).
    messenger.hideCurrentSnackBar();
    // Anti-doublon côté client : le bailleur ne peut pas lire les notifications
    // du locataire (RLS destinataire), donc on mémorise ce qu'il vient de
    // faire ; le serveur (RPC, retour 0) couvre les autres sessions.
    if (_notifiedIds.contains(r.id)) {
      _toast(messenger, 'Le locataire a déjà été prévenu.');
      return;
    }
    // Même porte que l'ouverture du document : prévenir le locataire d'une
    // quittance qui sortirait sans l'adresse du bailleur n'a pas de sens.
    final ok = await bailleurAdresseOk(
      context,
      r,
      onOuvrirProfil: widget.onOuvrirProfil,
      avantPrevenir: true,
    );
    if (!ok || !mounted) return;
    try {
      final n = await RecettesDatasource.notifyQuittanceDisponible(r.id);
      _notifiedIds.add(r.id);
      // E-mail en complément (best-effort : n'échoue jamais l'action ; le
      // serveur limite à 1 envoi / 24 h par ligne et type de document).
      final mail = await RecettesDatasource.sendQuittanceEmail(r.id);
      messenger.hideCurrentSnackBar();
      _toast(
        messenger,
        mail == QuittanceEmailResult.sent
            ? 'E-mail envoyé : ${quittanceTitre(kind).toLowerCase()} disponible dans l\'espace Finances du locataire.'
            : n > 0
                ? 'Notification envoyée (e-mail non envoyé).'
                : 'Le locataire a déjà été prévenu.',
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Text('Notification impossible : $e'),
        backgroundColor: AppColors.error,
        duration: const Duration(seconds: 4),
      ));
    }
  }

  /// Snackbar court et flottant (ne couvre pas la barre d'actions).
  void _toast(ScaffoldMessengerState messenger, String message) {
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 4),
    ));
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Menu déroulant compact des filtres (locataire / chambre / période / tri).
class _FilterDropdown<T> extends StatelessWidget {
  final String keyName;
  final String hint;
  final T? value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;
  final bool allowClear;

  const _FilterDropdown({
    required this.keyName,
    required this.hint,
    required this.value,
    required this.items,
    required this.onChanged,
    this.allowClear = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        border: Border.all(
            color: value != null && allowClear
                ? AppColors.primary
                : AppColors.outlineVariant),
        borderRadius: AppRadius.borderMd,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          key: Key(keyName),
          value: value,
          isDense: true,
          hint: Text(hint, style: AppTypography.labelMd),
          onChanged: onChanged,
          items: [
            if (allowClear)
              DropdownMenuItem<T?>(
                value: null,
                child: Text(hint, style: AppTypography.labelMd),
              ),
            for (final e in items.entries)
              DropdownMenuItem<T?>(
                value: e.key,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Text(e.value,
                      style: AppTypography.labelMd,
                      overflow: TextOverflow.ellipsis),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final double amount;
  final String? caption;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  const _SummaryChip({
    required this.label,
    required this.amount,
    this.caption,
    required this.color,
    required this.selected,
    this.onTap,
  });

  static final _fmt =
      NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        constraints: const BoxConstraints(minWidth: 150, maxWidth: 260),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : AppColors.surfaceContainerLowest,
          border: Border.all(
            color: selected ? color : AppColors.outlineVariant,
            width: selected ? 2 : 1,
          ),
          borderRadius: AppRadius.borderMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style:
                    AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant)),
            Text(_fmt.format(amount),
                style: AppTypography.dataMd.copyWith(
                    color: color, fontWeight: FontWeight.w700, fontSize: 18)),
            if (caption != null)
              Text(caption!,
                  style: AppTypography.labelSm
                      .copyWith(color: AppColors.onSurfaceVariant),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Libellé de l'entrée « Prévenir » du menu ⋮ d'une ligne de Recettes : sur une
/// ligne déjà reçue, l'action prévient que le DOCUMENT est disponible.
@visibleForTesting
String notifyMenuLabel(String statut) =>
    statut == 'recu' ? 'Prévenir : document disponible' : 'Prévenir le locataire';

class _ActionMenu extends StatelessWidget {
  final RecetteModel recette;
  final VoidCallback onMarkPaid;
  final VoidCallback onMarkUnpaid;
  final VoidCallback onMarkLate;

  /// `null` = ligne sans quittance/reçu (pas d'entrée « Prévenir »).
  final VoidCallback? onNotifier;

  const _ActionMenu({
    required this.recette,
    required this.onMarkPaid,
    required this.onMarkUnpaid,
    required this.onMarkLate,
    this.onNotifier,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 20),
      tooltip: 'Actions',
      onSelected: (v) {
        if (v == 'paid') onMarkPaid();
        if (v == 'unpaid') onMarkUnpaid();
        if (v == 'late') onMarkLate();
        if (v == 'notify') onNotifier?.call();
      },
      itemBuilder: (_) => [
        if (recette.statut != 'recu')
          PopupMenuItem(
            value: 'paid',
            child: Row(children: [
              const Icon(Icons.check_circle_outline, size: 18),
              const SizedBox(width: 8),
              Text(recette.isPartiel
                  ? 'Enregistrer un paiement'
                  : recette.isRemboursement
                      ? 'Marquer payé'
                      : 'Marquer reçu'),
            ]),
          ),
        if (onNotifier != null)
          PopupMenuItem(
            value: 'notify',
            child: Row(children: [
              const Icon(Icons.notifications_active_outlined, size: 18),
              const SizedBox(width: 8),
              // Ligne déjà « Reçu » : on ne prévient pas d'un paiement à venir
              // mais d'un document (quittance/reçu) prêt à consulter.
              Text(notifyMenuLabel(recette.statut)),
            ]),
          ),
        if (recette.statut != 'en_retard' && recette.statut != 'recu')
          const PopupMenuItem(
            value: 'late',
            child: Row(children: [
              Icon(Icons.warning_amber_outlined, size: 18),
              SizedBox(width: 8),
              Text('Marquer en retard'),
            ]),
          ),
        // Action destructive : isolée par un séparateur, en dernier et en
        // couleur d'erreur — elle ne doit pas être frôlée par « Prévenir le
        // locataire » (W4-14).
        if (recette.statut == 'recu' || recette.isPartiel) ...[
          if (recette.statut != 'recu' || onNotifier != null)
            const PopupMenuDivider(),
          PopupMenuItem(
            value: 'unpaid',
            child: Row(children: [
              Icon(Icons.undo, size: 18, color: AppColors.error),
              const SizedBox(width: 8),
              Text('Annuler paiement',
                  style: TextStyle(color: AppColors.error)),
            ]),
          ),
        ],
      ],
    );
  }
}

enum _SortField {
  immeuble,
  codeFacture,
  fournisseur,
  type,
  ht,
  ttc,
  statut,
}

class _FacturesTable extends StatefulWidget {
  final List<FactureModel> factures;
  final ValueChanged<FactureModel> onVoir;
  final ValueChanged<FactureModel> onModifier;

  const _FacturesTable({
    required this.factures,
    required this.onVoir,
    required this.onModifier,
  });

  @override
  State<_FacturesTable> createState() => _FacturesTableState();
}

class _FacturesTableState extends State<_FacturesTable> {
  _SortField? _sortField;
  bool _sortAscending = true;

  List<FactureModel> get _sorted {
    if (_sortField == null) return widget.factures;
    final list = [...widget.factures];
    list.sort((a, b) {
      final cmp = switch (_sortField!) {
        _SortField.immeuble =>
          (a.immeubleName ?? '').compareTo(b.immeubleName ?? ''),
        _SortField.codeFacture =>
          (a.codeFacture ?? '').compareTo(b.codeFacture ?? ''),
        _SortField.fournisseur => a.fournisseur.compareTo(b.fournisseur),
        _SortField.type => a.typeFacture.compareTo(b.typeFacture),
        _SortField.ht => (a.montantHt ?? 0).compareTo(b.montantHt ?? 0),
        _SortField.ttc => (a.montantTtc ?? 0).compareTo(b.montantTtc ?? 0),
        _SortField.statut => a.statut.compareTo(b.statut),
      };
      return _sortAscending ? cmp : -cmp;
    });
    return list;
  }

  void _onSort(_SortField field, bool ascending) {
    setState(() {
      _sortField = field;
      _sortAscending = ascending;
    });
  }

  int? _sortColIndex(bool narrow) {
    if (_sortField == null) return null;
    final fields = [
      _SortField.immeuble,
      _SortField.codeFacture,
      _SortField.fournisseur,
      if (!narrow) _SortField.type,
      _SortField.ht,
      _SortField.ttc,
      if (!narrow) _SortField.statut,
    ];
    final i = fields.indexOf(_sortField!);
    return i == -1 ? null : i;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < AppBreakpoints.tableToCards;
        final sorted = _sorted;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                sortColumnIndex: _sortColIndex(narrow),
                sortAscending: _sortAscending,
                columnSpacing: AppSpacing.lg,
                headingRowColor: WidgetStateProperty.all(
                  AppColors.surfaceContainerLow,
                ),
                columns: [
                  DataColumn(
                    label: const Text('Immeuble'),
                    onSort: (_, asc) => _onSort(_SortField.immeuble, asc),
                  ),
                  DataColumn(
                    label: const Text('N° Facture'),
                    onSort: (_, asc) => _onSort(_SortField.codeFacture, asc),
                  ),
                  DataColumn(
                    label: const Text('Fournisseur'),
                    onSort: (_, asc) => _onSort(_SortField.fournisseur, asc),
                  ),
                  if (!narrow)
                    DataColumn(
                      label: const Text('Type'),
                      onSort: (_, asc) => _onSort(_SortField.type, asc),
                    ),
                  DataColumn(
                    label: const Text('HT (€)'),
                    numeric: true,
                    onSort: (_, asc) => _onSort(_SortField.ht, asc),
                  ),
                  DataColumn(
                    label: const Text('TTC (€)'),
                    numeric: true,
                    onSort: (_, asc) => _onSort(_SortField.ttc, asc),
                  ),
                  if (!narrow)
                    DataColumn(
                      label: const Text('Statut'),
                      onSort: (_, asc) => _onSort(_SortField.statut, asc),
                    ),
                  const DataColumn(label: Text('Actions')),
                ],
                rows: sorted.map((f) {
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          f.immeubleName ?? '—',
                          style: AppTypography.bodyMd,
                        ),
                      ),
                      DataCell(
                        Text(
                          f.codeFacture ?? '—',
                          style: AppTypography.bodyMd,
                        ),
                      ),
                      DataCell(
                        Text(f.fournisseur, style: AppTypography.bodyMd),
                      ),
                      if (!narrow)
                        DataCell(
                          Text(f.typeFacture, style: AppTypography.bodyMd),
                        ),
                      DataCell(
                        Text(
                          f.montantHt != null
                              ? f.montantHt!.toStringAsFixed(2)
                              : '—',
                          style: AppTypography.bodyMd,
                        ),
                      ),
                      DataCell(
                        Text(
                          f.montantTtc != null
                              ? f.montantTtc!.toStringAsFixed(2)
                              : '—',
                          style: AppTypography.bodyMd,
                        ),
                      ),
                      if (!narrow) DataCell(_StatutBadge(statut: f.statut)),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Tooltip(
                              message: 'Voir',
                              child: IconButton(
                                icon: const Icon(Icons.search, size: 18),
                                color: AppColors.primary,
                                onPressed: () => widget.onVoir(f),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                              ),
                            ),
                            PermissionGate(
                              permission: Perm.facturesEdit,
                              child: Tooltip(
                                message: 'Modifier',
                                child: IconButton(
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                  color: AppColors.onSurfaceVariant,
                                  onPressed: () => widget.onModifier(f),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _StatutBadge extends StatelessWidget {
  final String statut;
  const _StatutBadge({required this.statut});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (statut) {
      'Payée' => (AppColors.tertiaryFixed, AppColors.onTertiaryFixedVariant),
      'En litige' => (AppColors.errorContainer, AppColors.onErrorContainer),
      _ => (AppColors.secondaryFixed, AppColors.onSecondaryFixedVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(statut, style: AppTypography.labelSm.copyWith(color: fg)),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onAjouter;
  const _EmptyState({required this.onAjouter});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 64,
              color: AppColors.outline,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Aucune facture enregistrée', style: AppTypography.titleLg),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Ajoutez votre première facture pour commencer.',
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xl),
            FilledButton.icon(
              onPressed: onAjouter,
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une facture'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Overlay em tela cheia para ver ou editar uma factura a partir da lista.
/// Chamado pelo ProprietaireProfilPage quando o usuário clica nos ícones.
class FactureDetailOverlay extends StatelessWidget {
  final FactureModel facture;
  final bool readOnly;
  final VoidCallback onClose;
  final VoidCallback onSaved;

  const FactureDetailOverlay({
    super.key,
    required this.facture,
    required this.readOnly,
    required this.onClose,
    required this.onSaved,
  });

  @override
  Widget build(BuildContext context) {
    // Le header (titre + Enregistrer/Fermer) est rendu par NouvelleFacturePage.
    return NouvelleFacturePage(
      facture: facture,
      readOnly: readOnly,
      onSaved: onSaved,
      onClose: onClose,
    );
  }
}
