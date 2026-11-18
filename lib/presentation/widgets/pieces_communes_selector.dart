import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/pieces_communes_seed.dart';
import 'package:habitafrance/presentation/widgets/quantity_stepper.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Sélection des pièces communes à générer à la création d'un immeuble
/// (cases à cocher + quantité), avec le **récapitulatif toujours visible** de
/// ce qui sera créé à l'enregistrement.
///
/// Écrit directement dans le [draft] (rien ne va en base avant « Enregistrer »)
/// et prévient le parent par [onChanged] pour qu'il se reconstruise.
///
/// * Les pièces de [kPiecesCommunesParDefaut] arrivent cochées quand le
///   brouillon vient de `ImmeubleDraft.avecPiecesParDefaut()` — tout reste
///   décochable.
/// * [meuble] vrai → chaque pièce affiche son nombre d'articles et l'option
///   « Inventaire allégé » apparaît (jeu minimal : sans vaisselle, ustensiles
///   ni petits accessoires).
class PiecesCommunesSelector extends StatelessWidget {
  final ImmeubleDraft draft;

  /// « Location meublée ? » — null tant que non choisi.
  final bool? meuble;

  /// Appelé après chaque modification du brouillon.
  final VoidCallback onChanged;

  const PiecesCommunesSelector({
    super.key,
    required this.draft,
    required this.meuble,
    required this.onChanged,
  });

  PieceDraft? _pour(String nom) =>
      draft.pieces.where((p) => p.nom == nom).firstOrNull;

  void _toggle(String nom, bool selected) {
    draft.pieces.removeWhere((p) => p.nom == nom);
    if (selected) draft.pieces.add(PieceDraft(nom: nom, quantite: 1));
    draft.inventaireGenere = false; // la sélection a changé
    onChanged();
  }

  void _quantite(String nom, int q) {
    _pour(nom)?.quantite = q;
    draft.inventaireGenere = false;
    onChanged();
  }

  /// Récapitulatif de la sélection courante (pur — voir [recapPiecesCommunes]).
  static ({int pieces, int articles}) recap(ImmeubleDraft draft, bool? meuble) =>
      recapPiecesCommunes(
        [for (final p in draft.pieces) (nom: p.nom, quantite: p.quantite)],
        meuble: meuble == true,
        minimal: draft.inventaireAllege,
      );

  /// Phrase du récapitulatif, accordée au nombre.
  static String recapLabel(ImmeubleDraft draft, bool? meuble) {
    final r = recap(draft, meuble);
    if (r.pieces == 0) {
      return 'Aucune pièce commune ne sera créée.';
    }
    final p = r.pieces > 1 ? '${r.pieces} pièces' : '1 pièce';
    if (meuble != true) {
      return r.pieces > 1
          ? "$p seront créées à l'enregistrement."
          : "$p sera créée à l'enregistrement.";
    }
    final a = r.articles > 1 ? '${r.articles} articles' : '${r.articles} article';
    return "$p et $a d'inventaire seront créés à l'enregistrement.";
  }

  @override
  Widget build(BuildContext context) {
    final meublee = meuble == true;
    final confirme = draft.inventaireGenere && draft.pieces.isNotEmpty;
    final recapColor = confirme ? AppColors.tertiary : AppColors.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Disposition en colonnes pour limiter la hauteur ; le sélecteur de
        // quantité n'apparaît qu'une fois la pièce cochée, à côté de la case.
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
            const gap = AppSpacing.md;
            final itemW = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: AppSpacing.xs,
              children: [
                for (final seed in kPiecesCommunesSeed)
                  SizedBox(
                    width: cols == 1 ? c.maxWidth : itemW,
                    child: _PieceSelectRow(
                      nom: seed.nom,
                      draft: _pour(seed.nom),
                      articles: meublee
                          ? seed
                                .equipementsPour(minimal: draft.inventaireAllege)
                                .length
                          : null,
                      onToggle: (v) => _toggle(seed.nom, v),
                      onQuantite: (q) => _quantite(seed.nom, q),
                    ),
                  ),
              ],
            );
          },
        ),
        if (meublee) ...[
          const SizedBox(height: AppSpacing.xs),
          CheckboxListTile(
            key: const ValueKey('inventaire_allege'),
            value: draft.inventaireAllege,
            onChanged: (v) {
              draft.inventaireAllege = v ?? false;
              draft.inventaireGenere = false;
              onChanged();
            },
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: AppColors.primary,
            title: const Text('Inventaire allégé (jeu minimal)'),
            subtitle: const Text(
              'Sans le détail de la vaisselle, des ustensiles et des petits '
              'accessoires — vous pourrez les ajouter à la main ensuite.',
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        Row(
          key: const ValueKey('recap_pieces_communes'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              confirme ? Icons.check_circle_outline : Icons.info_outline,
              size: 16,
              color: recapColor,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                recapLabel(draft, meuble),
                style: AppTypography.labelSm.copyWith(color: recapColor),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Ligne de sélection d'une pièce commune : case à cocher + nom (+ nombre
/// d'articles en meublé), et — une fois cochée — le sélecteur de quantité.
class _PieceSelectRow extends StatelessWidget {
  final String nom;
  final PieceDraft? draft;

  /// Articles d'inventaire créés pour UNE pièce de ce type (null = non meublé).
  final int? articles;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onQuantite;

  const _PieceSelectRow({
    required this.nom,
    required this.draft,
    required this.articles,
    required this.onToggle,
    required this.onQuantite,
  });

  @override
  Widget build(BuildContext context) {
    final selected = draft != null;
    return Row(
      children: [
        Checkbox(
          key: ValueKey('piece_commune_$nom'),
          value: selected,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: (v) => onToggle(v ?? false),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                nom,
                style: AppTypography.bodyMd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (articles != null)
                Text(
                  articles! > 1 ? '$articles articles' : '$articles article',
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        if (selected) ...[
          const SizedBox(width: AppSpacing.xs),
          QuantityStepper(value: draft!.quantite, onChanged: onQuantite),
        ],
      ],
    );
  }
}
