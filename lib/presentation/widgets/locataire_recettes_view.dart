import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/utils/search_match.dart';
import 'package:habitafrance/data/models/recette.dart';
import 'package:habitafrance/presentation/finances/quittance_model.dart';
import 'package:habitafrance/presentation/finances/quittance_pdf_builder.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';
import 'package:habitafrance/presentation/widgets/finance_summary_chip.dart';
import 'package:habitafrance/presentation/widgets/recette_nature_badge.dart';
import 'package:habitafrance/presentation/widgets/recette_row_widgets.dart';
import 'package:habitafrance/presentation/widgets/recette_selection.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Corps de « Mes Finances » (locataire) : recherche, 4 cartes de synthèse
/// (par **solde** — un acompte compte comme payé pour sa part), puis tableau
/// (≥ 1300 px, [AppBreakpoints.recettesTableToCards]) ou cartes (en dessous) triés par échéance croissante. Les pièces
/// d'affichage (Nature, « Partiel », « reçu X · reste Y ») sont celles du
/// propriétaire ([recette_row_widgets.dart]). Public pour les tests de widget.
class LocataireRecettesView extends StatefulWidget {
  final List<RecetteModel> recettes;

  /// Carte « Comment payer ? » (affichée au-dessus des cartes de synthèse).
  final Widget Function() payCardBuilder;

  const LocataireRecettesView({
    super.key,
    required this.recettes,
    required this.payCardBuilder,
  });

  @override
  State<LocataireRecettesView> createState() => _LocataireRecettesViewState();
}

class _LocataireRecettesViewState extends State<LocataireRecettesView> {
  // 'a_payer' | 'a_recevoir' | 'recu' | 'en_retard' | null (tous).
  String? _filtreChip;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(
      () => setState(() => _query = _searchCtrl.text.toLowerCase()),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _payCard() => widget.payCardBuilder();

  List<RecetteModel> _filter(List<RecetteModel> all) {
    var result = all;
    if (_filtreChip != null) {
      result = result
          .where((r) => locataireRecetteMatchesChip(r, _filtreChip!))
          .toList();
    }
    if (_query.isNotEmpty) {
      // Mêmes règles que la recherche du propriétaire : tous les mots, ordre
      // libre, sans accent ni casse.
      result = result
          .where(
            (r) => matchesSearchTokens(_query, [
              r.moisLabel,
              r.libelle,
              r.nature.label,
              r.lieuLabel,
              r.notes,
            ]),
          )
          .toList();
    }
    // Ordre croissant d'échéance (dépôt avant loyer le même jour).
    return sortRecettes(result);
  }

  /// Sous ce seuil (largeur réelle du composant) : cartes au lieu du tableau.
  /// 8 colonnes jusqu'à « Document » : voir [AppBreakpoints.recettesTableToCards]
  /// (W4-14).
  static const double _cardsBreakpoint = AppBreakpoints.recettesTableToCards;

  /// Quittance (loyer soldé) / reçu (dépôt, paiement partiel) : le locataire
  /// télécharge le sien ; « — » quand la ligne n'ouvre droit à aucun document.
  Widget _documentAction(RecetteModel r, {Widget empty = const Text('—')}) {
    final kind = quittanceKindOf(r);
    if (kind == null) return empty;
    return DocumentPdfButton(
      label: quittanceButtonLabel(kind),
      onPressed: () => showQuittancePreview(context, r),
    );
  }

  // La page entière défile (une seule barre de défilement) : la liste prend sa
  // hauteur naturelle au lieu de défiler dans une boîte de hauteur fixe.
  Widget _buildCards(List<RecetteModel> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) const SizedBox(height: AppSpacing.sm),
        RecetteCard(
          recette: rows[i],
          pointDeVue: RecettePointDeVue.locataire,
          actions: _documentAction(rows[i], empty: const SizedBox.shrink()),
        ),
      ],
    ],
  );

  Widget _buildTable(List<RecetteModel> rows, double maxWidth) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: maxWidth),
        child: DataTable(
          columnSpacing: AppSpacing.lg,
          headingRowColor: WidgetStateProperty.all(
            AppColors.surfaceContainerLow,
          ),
          columns: const [
            DataColumn(label: Text('Échéance')),
            DataColumn(label: Text('Nature')),
            DataColumn(label: Text('Libellé')),
            DataColumn(label: Text('Bien')),
            DataColumn(label: Text('Montant (€)'), numeric: true),
            DataColumn(label: Text('Statut')),
            DataColumn(label: Text('Payé le')),
            DataColumn(label: Text('Document')),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                cells: [
                  DataCell(Text(r.echeanceLabel, style: AppTypography.dataMd)),
                  DataCell(RecetteNatureBadge(nature: r.nature)),
                  DataCell(Text(r.libelle, style: AppTypography.bodyMd)),
                  DataCell(
                    Text(
                      r.lieuLabel,
                      style: AppTypography.bodyMd,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DataCell(
                    RecetteMontantCell(
                      recette: r,
                      align: CrossAxisAlignment.end,
                    ),
                  ),
                  DataCell(
                    RecetteStatutBadge(
                      recette: r,
                      pointDeVue: RecettePointDeVue.locataire,
                    ),
                  ),
                  DataCell(RecetteReceptionText(recette: r)),
                  DataCell(_documentAction(r)),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.recettes;
    final filtered = _filter(all);
    // Cartes par SOLDE (acompte compris), sur toutes les lignes.
    final totals = computeLocataireRecetteTotals(all);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pas de barre de recherche au-dessus d'une liste vide (rien à chercher).
        if (all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Rechercher par mois, bien…',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'Effacer',
                        onPressed: _searchCtrl.clear,
                      )
                    : null,
                isDense: true,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
              ),
            ),
          ),
        Expanded(
          child: all.isEmpty
              // Avant la signature du bail : pas d'échéance, mais le
              // locataire doit déjà savoir à qui et comment payer.
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _payCard(),
                      const SizedBox(height: AppSpacing.xl),
                      Icon(
                        Icons.payments_outlined,
                        size: 56,
                        color: AppColors.outline,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Vos échéances apparaîtront dès que le bail sera signé '
                        'par vous et par le propriétaire (dépôt de garantie + '
                        'loyers).',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMd.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              // La page défile en entier : la carte « Comment payer ? » garde sa
              // hauteur intrinsèque (plus de plafond qui tronquait sa dernière
              // ligne) et le tableau a une hauteur propre, sans écraser la carte.
              : LayoutBuilder(
                  builder: (ctx, vp) => SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Comment payer ? ───────────────────────────────────
                        _payCard(),
                        const SizedBox(height: AppSpacing.md),
                        // ── Résumé ────────────────────────────────────────────
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            FinanceSummaryChip(
                              label: 'À payer',
                              amount: totals.aPayer,
                              color: AppColors.primary,
                              selected: _filtreChip == 'a_payer',
                              onTap: () => setState(
                                () => _filtreChip = _filtreChip == 'a_payer'
                                    ? null
                                    : 'a_payer',
                              ),
                            ),
                            FinanceSummaryChip(
                              label: 'À recevoir',
                              amount: totals.aRecevoir,
                              color: AppColors.secondary,
                              selected: _filtreChip == 'a_recevoir',
                              onTap: () => setState(
                                () => _filtreChip = _filtreChip == 'a_recevoir'
                                    ? null
                                    : 'a_recevoir',
                              ),
                            ),
                            FinanceSummaryChip(
                              label: 'Payé',
                              amount: totals.paye,
                              color: AppColors.tertiary,
                              selected: _filtreChip == 'recu',
                              onTap: () => setState(
                                () => _filtreChip = _filtreChip == 'recu'
                                    ? null
                                    : 'recu',
                              ),
                            ),
                            FinanceSummaryChip(
                              label: 'En retard',
                              amount: totals.enRetard,
                              color: AppColors.error,
                              selected: _filtreChip == 'en_retard',
                              onTap: () => setState(
                                () => _filtreChip = _filtreChip == 'en_retard'
                                    ? null
                                    : 'en_retard',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Tableau / cartes (hauteur naturelle : la page
                        // défile en entier, pas de boîte qui défile dedans) ──
                        if (filtered.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.xl),
                            child: Center(
                              child: Text(
                                'Aucune échéance pour ce filtre.',
                                style: AppTypography.bodyMd.copyWith(
                                  color: AppColors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (ctx, constraints) =>
                                constraints.maxWidth < _cardsBreakpoint
                                ? _buildCards(filtered)
                                : _buildTable(filtered, constraints.maxWidth),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
