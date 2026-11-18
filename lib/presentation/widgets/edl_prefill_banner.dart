import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/edl_prefill.dart';
import 'package:habitafrance/data/edl_prefill_logic.dart';
import 'package:habitafrance/data/datasources/edl_details.dart';
import 'package:habitafrance/data/models/edl_details.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Petit selo discret « Pré-rempli » à poser à côté d'un champ repris
/// automatiquement.
class PrefillBadge extends StatelessWidget {
  const PrefillBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        'Pré-rempli',
        style: AppTypography.labelSm.copyWith(
          color: AppColors.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Bandeau « N champs pré-remplis » : liste les champs repris (avec selo,
/// tous modifiables) et ceux à compléter à la main (avec l'indication).
/// Rien n'est écrit par ce widget.
class EdlPrefillBanner extends StatelessWidget {
  final List<PrefilledField> fields;

  /// Indicateur du dossier (ex. « Dossier : 2 documents partagés »).
  final String? dossierLabel;

  /// Ouvre le dossier du locataire (F1).
  final VoidCallback? onDossier;

  /// Édition manuelle d'un champ (crayon / « Saisir »).
  final ValueChanged<PrefilledField>? onEdit;

  const EdlPrefillBanner({
    super.key,
    required this.fields,
    this.dossierLabel,
    this.onDossier,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    if (fields.isEmpty && dossierLabel == null) return const SizedBox.shrink();
    final n = prefilledCount(fields);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.auto_fix_high_outlined,
                  size: 16, color: AppColors.secondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  prefillSummary(n),
                  style: AppTypography.labelMd.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          for (final f in fields) ...[
            const SizedBox(height: 6),
            _FieldRow(field: f, onEdit: onEdit),
          ],
          if (dossierLabel != null) ...[
            const SizedBox(height: 6),
            // Wrap (et non Row/Expanded) : le bandeau peut se retrouver dans une
            // colonne très étroite — le texte ne doit jamais s'écraser à
            // 1 caractère de large (constaté en UI).
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 2,
              children: [
                Icon(Icons.folder_shared_outlined,
                    size: 16, color: AppColors.onSurfaceVariant),
                Text(
                  dossierLabel!,
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                if (onDossier != null)
                  TextButton(
                    onPressed: onDossier,
                    child: const Text('Dossier du locataire'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  final PrefilledField field;
  final ValueChanged<PrefilledField>? onEdit;
  const _FieldRow({required this.field, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final filled = field.isFilled;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                field.label,
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              Text(
                filled ? field.value! : (field.hint ?? '—'),
                style: AppTypography.bodyMd.copyWith(
                  color: filled
                      ? AppColors.onSurface
                      : AppColors.onSurfaceVariant,
                  fontStyle: filled ? FontStyle.normal : FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        if (filled && field.auto) ...[
          const SizedBox(width: 6),
          const PrefillBadge(),
        ],
        if (onEdit != null)
          filled
              ? IconButton(
                  tooltip: 'Modifier',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => onEdit!(field),
                )
              : TextButton(
                  onPressed: () => onEdit!(field),
                  child: const Text('Saisir'),
                ),
      ],
    );
  }
}

/// « Candidat pour cette chambre » : puces à 1 clic au-dessus de la recherche.
/// Se charge seul (best-effort) ; invisible s'il n'y a aucun candidat.
/// Choisir un candidat appelle [onPick] avec un `UsersClient` minimal (id + nom) :
/// le message initial de la candidature n'est PAS copié.
class EdlCandidateSuggestions extends StatefulWidget {
  final int immeubleId;
  final int? chambreId;
  final Set<String> selectedIds;
  final ValueChanged<UsersClient> onPick;

  /// Injectable pour les tests.
  final Future<List<CandidateSuggestion>> Function()? loader;

  const EdlCandidateSuggestions({
    super.key,
    required this.immeubleId,
    this.chambreId,
    this.selectedIds = const {},
    required this.onPick,
    this.loader,
  });

  @override
  State<EdlCandidateSuggestions> createState() =>
      _EdlCandidateSuggestionsState();
}

class _EdlCandidateSuggestionsState extends State<EdlCandidateSuggestions> {
  late final Future<List<CandidateSuggestion>> _future;

  @override
  void initState() {
    super.initState();
    _future =
        widget.loader?.call() ??
        EdlPrefillDatasource.candidates(
          immeubleId: widget.immeubleId,
          chambreId: widget.chambreId,
        );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CandidateSuggestion>>(
      future: _future,
      builder: (context, snap) {
        final list = [
          for (final c in snap.data ?? const <CandidateSuggestion>[])
            if (!widget.selectedIds.contains(c.locataireId)) c,
        ];
        if (list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.chambreId != null
                    ? 'Candidat pour cette chambre'
                    : 'Candidat pour ce bien',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in list)
                    ActionChip(
                      avatar: Icon(Icons.person_add_alt_1_outlined,
                          size: 16, color: AppColors.primary),
                      label: Text(c.nom),
                      onPressed: () => widget.onPick(
                        UsersClient(
                          id: c.locataireId,
                          createdAt: DateTime.now(),
                          email: '',
                          fullName: c.nom,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Saisie/édition manuelle de l'adresse d'un preneur (écrit dans
/// `etat_de_lieux_preneurs` uniquement). Retourne `true` si enregistrée.
Future<bool> editPreneurAdresse(BuildContext context, EdlPreneur p) async {
  final ctrl = TextEditingController(text: p.adresse ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Adresse — ${p.nom ?? 'Locataire'}'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLines: 2,
        maxLength: 300,
        decoration: const InputDecoration(
          labelText: 'Adresse postale',
          isDense: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
  final text = ctrl.text.trim();
  ctrl.dispose();
  if (ok != true || p.id == null) return false;
  await EdlDetailsDatasource.updatePreneur(
    p.id!,
    EdlPreneur(
      id: p.id,
      etatDesLieuxId: p.etatDesLieuxId,
      locataireId: p.locataireId,
      nom: p.nom,
      adresse: text.isEmpty ? null : text,
      ordre: p.ordre,
    ),
  );
  return true;
}
