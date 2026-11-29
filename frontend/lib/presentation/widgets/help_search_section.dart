import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/help_index.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Faut-il fermer le tiroir de navigation (écran étroit) ? Oui quand il est
/// ouvert et que la recherche globale a une réponse « Aide » à montrer : sinon
/// le tiroir reste devant le résultat qu'on vient de demander.
bool shouldCloseDrawerForHelp({
  required bool drawerOpen,
  required String query,
  HelpAudience audience = HelpAudience.proprietaire,
}) =>
    drawerOpen &&
    query.isNotEmpty &&
    searchHelp(query, audience: audience).isNotEmpty;

/// Délai avant de fermer le tiroir : laisse finir la frappe (le champ de
/// recherche est dans le tiroir).
const Duration kHelpDrawerCloseDelay = Duration(milliseconds: 700);

/// Section **« Aide »** des résultats de la recherche globale : « où est-ce que
/// je fais … ? ». Les correspondances viennent de `searchHelp` (`help_index.dart`).
///
/// Une entrée dont la destination figure dans [navigable] est **cliquable**
/// (→ [onNavigate]) ; sinon on n'affiche que le texte « Où trouver : menu › … ».
/// N'affiche rien (`SizedBox.shrink`) quand rien ne correspond.
class HelpSearchSection extends StatelessWidget {
  final String query;
  final HelpAudience audience;
  final Set<HelpDestination> navigable;
  final ValueChanged<HelpDestination>? onNavigate;

  const HelpSearchSection({
    super.key,
    required this.query,
    this.audience = HelpAudience.proprietaire,
    this.navigable = const {},
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final entries = searchHelp(query, audience: audience, limit: 4);
    if (entries.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline, size: 18, color: AppColors.primary),
              const SizedBox(width: AppSpacing.xs),
              Text('Aide', style: AppTypography.titleLg),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final e in entries)
            _HelpTile(
              entry: e,
              onTap: onNavigate != null && navigable.contains(e.destination)
                  ? () => onNavigate!(e.destination)
                  : null,
            ),
        ],
      ),
    );
  }
}

class _HelpTile extends StatelessWidget {
  final HelpEntry entry;
  final VoidCallback? onTap;
  const _HelpTile({required this.entry, this.onTap});

  @override
  Widget build(BuildContext context) {
    final muted =
        AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant);
    return Semantics(
      button: onTap != null,
      label: '${entry.title}. Où trouver : ${entry.path}',
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.borderMd,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, style: AppTypography.labelMd),
                    const SizedBox(height: 2),
                    Text('Où trouver : ${entry.path}',
                        style: AppTypography.bodyMd),
                    const SizedBox(height: 2),
                    Text(entry.hint, style: muted),
                  ],
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.sm),
                  child: Icon(Icons.arrow_forward,
                      size: 18, color: AppColors.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Message « Aucun résultat pour « x » » d'une page de résultats de biens.
///
/// **Se tait** quand la section « Aide » a, elle, des correspondances pour la
/// même [query] : afficher « Aucun résultat » juste sous une réponse « Aide »
/// se contredisait (« où résilier ? » → réponse + « aucun résultat »).
class SearchNoResultsNotice extends StatelessWidget {
  final String query;
  final HelpAudience audience;

  const SearchNoResultsNotice({
    super.key,
    required this.query,
    this.audience = HelpAudience.proprietaire,
  });

  @override
  Widget build(BuildContext context) {
    if (searchHelp(query, audience: audience).isNotEmpty) {
      return const SizedBox.shrink();
    }
    return Center(
      child: Text(
        'Aucun résultat pour « $query »',
        style: AppTypography.bodyMd.copyWith(
          color: AppColors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Enveloppe d'une page de résultats : la section « Aide » au-dessus (bornée à
/// ~45 % de la hauteur, défilable), puis [child] — les résultats de biens —
/// dans le reste de l'espace.
class SearchResultsWithHelp extends StatelessWidget {
  final String query;
  final HelpAudience audience;
  final Set<HelpDestination> navigable;
  final ValueChanged<HelpDestination>? onNavigate;
  final Widget child;

  const SearchResultsWithHelp({
    super.key,
    required this.query,
    required this.child,
    this.audience = HelpAudience.proprietaire,
    this.navigable = const {},
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    if (searchHelp(query, audience: audience).isEmpty) return child;
    return LayoutBuilder(
      builder: (context, c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: c.hasBoundedHeight ? c.maxHeight * 0.45 : 360,
            ),
            child: SingleChildScrollView(
              child: HelpSearchSection(
                query: query,
                audience: audience,
                navigable: navigable,
                onNavigate: onNavigate,
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
