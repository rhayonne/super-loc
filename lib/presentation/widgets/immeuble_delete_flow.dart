import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/immeuble_delete_policy.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Parcours « Supprimer l'immeuble » : compte ce qui est lié, **bloque** avec
/// une explication si l'immeuble a un historique (EDL/bail, recettes,
/// factures, demandes, chambre louée), sinon demande confirmation en disant ce
/// qui part, puis supprime.
///
/// Retourne `true` **seulement** si l'immeuble a bien été supprimé (l'appelant
/// quitte alors la fiche). Erreurs : `userMessage` (jamais d'exception brute).
///
/// [loadCounts] / [delete] sont injectables pour les tests (défaut : la base).
Future<bool> runImmeubleDeleteFlow(
  BuildContext context, {
  required int immeubleId,
  required String immeubleNom,
  Future<ImmeubleDeleteCounts> Function(int id)? loadCounts,
  Future<void> Function(int id)? delete,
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
    // snackbar) : pas de bouton destructif, juste « Compris ».
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suppression impossible'),
        content: Text(verdict.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Compris'),
          ),
        ],
      ),
    );
    return false;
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
    messenger.showSnackBar(SnackBar(
      content: Text(e is ImmeubleDeleteBlocked ? e.message : userMessage(e)),
    ));
    return false;
  }
  messenger.showSnackBar(const SnackBar(content: Text('Immeuble supprimé.')));
  return true;
}
