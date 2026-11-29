import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/models/edl_readiness.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Bandeau **non bloquant** de l'aperçu du bail : avertissements issus de
/// [EdlReadiness.avertissements] (ex. DPE de l'immeuble non renseigné). Il
/// informe, il n'empêche ni l'impression ni la signature. Rien n'est affiché
/// si [avertissements] est vide.
class BailAvertissementsBanner extends StatelessWidget {
  final List<EdlRequirement> avertissements;
  const BailAvertissementsBanner({super.key, required this.avertissements});

  /// Texte d'un avertissement : « À compléter — libellé : détail ».
  static String messageFor(EdlRequirement r) => r.detail == null
      ? 'À compléter — ${r.label}'
      : 'À compléter — ${r.label} : ${r.detail}';

  @override
  Widget build(BuildContext context) {
    if (avertissements.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 20, color: scheme.onSecondaryContainer),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              avertissements.map(messageFor).join('\n'),
              style: AppTypography.bodyMd
                  .copyWith(color: scheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}
