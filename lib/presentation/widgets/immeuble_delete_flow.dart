import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/immeuble_delete_policy.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Parcours « Supprimer l'immeuble » : compte ce qui est lié, **bloque** avec
/// une explication si l'immeuble a un historique (EDL/bail, recettes,
/// factures, demandes, chambre louée), sinon demande confirmation en disant ce
/// qui part, puis supprime.
///
/// Quand la suppression est **refusée** et que l'immeuble est encore actif, le
/// dialogue de refus propose aussi « Désactiver l'immeuble » (avec confirmation) :
/// l'immeuble disparaît des annonces sans perdre son historique.
///
/// Retourne `true` **seulement** si l'immeuble a bien été supprimé **ou
/// désactivé** (l'appelant quitte alors la fiche, qui n'est plus à jour).
/// Erreurs : `userMessage` (jamais d'exception brute).
///
/// [loadCounts] / [delete] / [deactivate] sont injectables pour les tests
/// (défaut : la base). [isActive] `false` = déjà désactivé, rien à proposer.
Future<bool> runImmeubleDeleteFlow(
  BuildContext context, {
  required int immeubleId,
  required String immeubleNom,
  bool isActive = true,
  Future<ImmeubleDeleteCounts> Function(int id)? loadCounts,
  Future<void> Function(int id)? delete,
  Future<void> Function(int id)? deactivate,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final ImmeubleDeleteCounts counts;
  try {
    counts = await (loadCounts ?? ImmeublesDatasource.deleteCounts)(immeubleId);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
    return false;
  }
  if (!context.mounted) return false;

  final verdict = evaluateImmeubleDelete(counts);
  if (!verdict.allowed) {
    // Refus expliqué dans un dialogue (la phrase est trop longue pour un
    // snackbar) : pas de bouton destructif. « Compris » ferme ; « Désactiver
    // l'immeuble » (si encore actif) est l'alternative que le texte suggère.
    final wantsDeactivate = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suppression impossible'),
        content: Text(verdict.message),
        actions: [
          if (isActive)
            AppButton.edit(
              label: "Désactiver l'immeuble",
              icon: Icons.visibility_off_outlined,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Compris'),
          ),
        ],
      ),
    );
    if (wantsDeactivate != true || !context.mounted) return false;
    final confirmed = await showConfirmDialog(
      context,
      title: "Désactiver l'immeuble ?",
      message:
          '« $immeubleNom » ne sera plus visible dans les annonces. '
          "Son historique (états des lieux, baux, recettes) est conservé et "
          "vous pourrez le réactiver à tout moment avec « Modifier ».",
      confirmLabel: 'Désactiver',
    );
    if (!confirmed || !context.mounted) return false;
    try {
      await (deactivate ?? (id) => ImmeublesDatasource.setActive(id, false))(
        immeubleId,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
      return false;
    }
    messenger.showSnackBar(
      const SnackBar(content: Text('Immeuble désactivé.')),
    );
    return true;
  }

  final ok = await showConfirmDialog(
    context,
    title: "Supprimer l'immeuble ?",
    message: immeubleDeleteConfirmMessage(immeubleNom, counts),
    confirmLabel: 'Supprimer',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;

  try {
    await (delete ?? ImmeublesDatasource.delete)(immeubleId);
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(e is ImmeubleDeleteBlocked ? e.message : userMessage(e)),
      ),
    );
    return false;
  }
  messenger.showSnackBar(const SnackBar(content: Text('Immeuble supprimé.')));
  return true;
}
