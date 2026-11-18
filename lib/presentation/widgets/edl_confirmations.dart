import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/users/proprietaires/edl_etat_usure.dart';
import 'package:habitafrance/presentation/widgets/edl_finalisation_recap.dart';
import 'package:habitafrance/theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Petites confirmations et bandeaux des fiches d'EDL (W3-4 / W3-5).
// Tout est paramétré (textes, listes) pour être testé sans base de données.

/// Bandeau (locataire) « Certaines pièces n'ont pas été renseignées… ».
/// Ne s'affiche pas quand rien ne manque. Non bloquant.
class EdlEtatsManquantsBanner extends StatelessWidget {
  final List<EdlEtatManquant> manquants;
  const EdlEtatsManquantsBanner({super.key, required this.manquants});

  @override
  Widget build(BuildContext context) {
    final msg = edlEtatsManquantsMessageLocataire(manquants);
    if (msg == null) return const SizedBox.shrink();
    return EdlWarningNote(
      noteKey: const ValueKey('etats-manquants-banner'),
      text: msg,
    );
  }
}

/// Confirmation avant « Accepter et signer » quand des lignes n'ont pas
/// d'état. Retourne `true` pour signer quand même.
Future<bool> showConfirmSignerAvecEtatsManquants(
  BuildContext context,
  List<EdlEtatManquant> manquants,
) async {
  final msg = edlEtatsManquantsMessageLocataire(manquants);
  if (msg == null) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Des pièces ne sont pas renseignées'),
      content: Text(msg),
      actions: [
        OutlinedButton(
          key: const ValueKey('signer-etats-revenir'),
          style: AppTheme.cancelButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Revenir au document'),
        ),
        FilledButton(
          key: const ValueKey('signer-etats-continuer'),
          style: AppTheme.saveButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Continuer vers la signature'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Confirmation avant de retirer un garant du bail. `true` = retirer.
Future<bool> showConfirmUnlinkGarant(
  BuildContext context, {
  required String garantNom,
  required bool avecGarant,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Retirer ce garant du bail ?'),
      content: Text(
        '« $garantNom » ne sera plus rattaché à ce bail.'
        '${avecGarant ? ' Le bail est « avec garant » : il ne pourra pas être '
            'signé tant qu\'un garant n\'est pas rattaché de nouveau.' : ''}',
      ),
      actions: [
        OutlinedButton(
          key: const ValueKey('unlink-garant-annuler'),
          style: AppTheme.cancelButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('unlink-garant-confirmer'),
          style: AppTheme.deleteButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Retirer le garant'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Confirmation de « Tout en bon état » pour une pièce/chambre : [count]
/// lignes sans état passeraient à « B ». `true` = appliquer.
Future<bool> showConfirmTousBonEtat(
  BuildContext context, {
  required String piece,
  required int count,
}) async {
  final lignes = count == 1 ? '1 ligne sans état' : '$count lignes sans état';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Tout en bon état ?'),
      content: Text(
        '$lignes dans « $piece » passeront à « B — Bon état ». Les lignes '
        'déjà renseignées ne sont pas modifiées. Vous attestez que ces '
        'éléments ont bien été contrôlés.',
      ),
      actions: [
        OutlinedButton(
          key: const ValueKey('bon-etat-annuler'),
          style: AppTheme.cancelButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('bon-etat-confirmer'),
          style: AppTheme.saveButtonStyle,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Mettre en bon état'),
        ),
      ],
    ),
  );
  return ok == true;
}
