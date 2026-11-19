import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_spacing.dart';

/// Disposition des cartes du haut d'une fiche d'état des lieux.
enum EdlTopLayout { threeColumns, twoPlusOne, stacked }

/// Décide la disposition d'après la largeur **réelle** de la zone de contenu
/// (`LayoutBuilder`, pas la fenêtre : la sidebar en consomme une partie).
///
/// - [hasLocataire] `true` (fiche individuelle : BIEN · LOCATAIRE · DATES) :
///   3 colonnes ≥ [AppBreakpoints.edlFicheTroisColonnes], 2 + 1 ≥
///   [AppBreakpoints.edlFicheDeuxColonnes], sinon empilées.
/// - [hasLocataire] `false` (fiche collective : BIEN · DATES) : 2 colonnes
///   ≥ [AppBreakpoints.edlFicheDeuxColonnes] (le résultat est alors
///   [EdlTopLayout.twoPlusOne] — DATES n'a pas de troisième carte), sinon
///   empilées.
EdlTopLayout edlTopLayoutFor(double width, {required bool hasLocataire}) {
  if (hasLocataire && width >= AppBreakpoints.edlFicheTroisColonnes) {
    return EdlTopLayout.threeColumns;
  }
  if (width >= AppBreakpoints.edlFicheDeuxColonnes) {
    return EdlTopLayout.twoPlusOne;
  }
  return EdlTopLayout.stacked;
}

/// Rangée de cartes BIEN · (LOCATAIRE) · DATES d'une fiche d'EDL, responsive par
/// largeur réelle ([edlTopLayoutFor]).
///
/// Pas d'`IntrinsicHeight` : les cartes contiennent des `Wrap` (puces) et la
/// recherche (`ListTile`), qui ne supportent pas les dimensions intrinsèques.
class EdlTopCardsLayout extends StatelessWidget {
  final Widget bien;
  final Widget? locataire;
  final Widget dates;

  const EdlTopCardsLayout({
    super.key,
    required this.bien,
    required this.dates,
    this.locataire,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final loc = locataire;
        final layout = edlTopLayoutFor(
          constraints.maxWidth,
          hasLocataire: loc != null,
        );
        const gap = SizedBox(width: AppSpacing.md);
        const vgap = SizedBox(height: AppSpacing.md);
        switch (layout) {
          case EdlTopLayout.threeColumns:
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: bien),
                gap,
                Expanded(flex: 3, child: loc!),
                gap,
                // DATES plus large : date de l'EDL + signature sur une ligne,
                // date du bail sur une autre.
                Expanded(flex: 4, child: dates),
              ],
            );
          case EdlTopLayout.twoPlusOne:
            if (loc == null) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: bien),
                  gap,
                  Expanded(flex: 2, child: dates),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: bien),
                    gap,
                    Expanded(child: loc),
                  ],
                ),
                vgap,
                dates,
              ],
            );
          case EdlTopLayout.stacked:
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [bien, vgap, ?loc, if (loc != null) vgap, dates],
            );
        }
      },
    );
  }
}
