import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';

/// Confirmation **standard** avant une action qui a un effet (surtout
/// destructif) : `AlertDialog` avec « Annuler » + bouton de confirmation.
///
/// Règle du projet (docs/PATTERNS.md §5.4) : toute action destructive
/// (supprimer, retirer, rompre) demande confirmation, et le texte dit **ce qui
/// sera perdu**. Ce helper donne à toutes le même gabarit — [destructive]
/// colore le bouton de confirmation en rouge (`AppButton.delete`), sinon il
/// prend l'action principale (`AppButton.primary`).
///
/// Retourne `true` **uniquement** si l'utilisateur confirme ; annuler, fermer
/// le dialogue ou cliquer à côté donnent `false` (jamais `null`).
///
/// [confirmKey] donne une clé au bouton de confirmation (tests de widget).
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Annuler',
  bool destructive = false,
  Key? confirmKey,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        AppButton.cancel(
          label: cancelLabel,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        if (destructive)
          AppButton.delete(
            key: confirmKey,
            label: confirmLabel,
            onPressed: () => Navigator.of(ctx).pop(true),
          )
        else
          AppButton.primary(
            key: confirmKey,
            label: confirmLabel,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
      ],
    ),
  );
  return ok == true;
}
