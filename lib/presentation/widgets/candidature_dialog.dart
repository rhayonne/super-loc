import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/users/locataires/mon_dossier_page.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Choix du locataire dans le pop-up de contact : candidater **avec** son dossier ?
class CandidatureSelection {
  final bool enabled;

  /// Ids des documents cochés (vide si [enabled] est faux).
  final List<int> documentIds;
  const CandidatureSelection({
    this.enabled = false,
    this.documentIds = const [],
  });
}

/// « 0 document sélectionné », « 1 document sélectionné », « N documents
/// sélectionnés » (pur, testé).
String selectionCounterLabel(int n) =>
    n > 1 ? '$n documents sélectionnés' : '$n document sélectionné';

/// Section « Candidater avec mon dossier » du pop-up « Entrer en contact » (pas
/// un second flux : le pop-up crée la demande + le message, cette section ne
/// fait que choisir **quels documents** accompagnent la demande).
///
/// Consentement **explicite et spécifique** (RGPD) : chaque document est une
/// case à cocher, **décochée par défaut** — rien n'est partagé tant que la
/// personne n'a pas coché elle-même (ou cliqué « Tout sélectionner », qui est
/// un geste volontaire). Partagé avec le seul propriétaire de CE bien, révocable
/// ensuite depuis la messagerie. Sans document, propose « Ajouter des
/// documents » mais n'empêche jamais de candidater sans dossier.
class CandidatureDossierSection extends StatefulWidget {
  final ValueChanged<CandidatureSelection> onChanged;
  final Future<List<DocumentTypeRef>> Function()? loadTypes;
  final Future<List<DocumentLocataire>> Function(String locataireId)? loadDocs;
  final String locataireId;

  /// Remplace l'ouverture de « Mon dossier » (tests).
  final Future<void> Function(BuildContext context)? openDossier;

  const CandidatureDossierSection({
    super.key,
    required this.locataireId,
    required this.onChanged,
    this.loadTypes,
    this.loadDocs,
    this.openDossier,
  });

  @override
  State<CandidatureDossierSection> createState() =>
      _CandidatureDossierSectionState();
}

class _CandidatureDossierSectionState extends State<CandidatureDossierSection> {
  bool _enabled = false;
  bool _loading = false;
  bool _failed = false;
  DossierSummary? _summary;
  List<DossierChoice> _choices = const [];
  final Set<int> _selected = {};

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final types =
          await (widget.loadTypes ?? DocumentsLocataireDatasource.listTypes)();
      final docs =
          await (widget.loadDocs ??
              DocumentsLocataireDatasource.listForLocataire)(
            widget.locataireId,
          );
      if (!mounted) return;
      setState(() {
        _summary = DossierSummary.from(types: types, docs: docs);
        _choices = buildDossierChoices(types: types, docs: docs);
        // Consentement explicite : aucun document n'est coché d'office. Au
        // rechargement (après « Ajouter des documents »), on ne garde que ce
        // qui était DÉJÀ coché et existe encore — un document nouvellement
        // ajouté n'est jamais coché à la place de la personne.
        final ids = _choices.map((c) => c.doc.id).toSet();
        _selected.retainAll(ids);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
    _emit();
  }

  void _emit() => widget.onChanged(
    CandidatureSelection(
      enabled: _enabled,
      documentIds: _enabled ? _selected.toList() : const [],
    ),
  );

  void _selectAll() {
    setState(() => _selected.addAll(_choices.map((c) => c.doc.id)));
    _emit();
  }

  void _clearSelection() {
    setState(_selected.clear);
    _emit();
  }

  Future<void> _toggle(bool v) async {
    setState(() => _enabled = v);
    if (v && _summary == null) {
      await _load();
    } else {
      _emit();
    }
  }

  Future<void> _completer() async {
    final open = widget.openDossier ?? _defaultOpenDossier;
    await open(context);
    if (mounted) await _load();
  }

  static Future<void> _defaultOpenDossier(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(AppSpacing.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 720),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Mon dossier', style: AppTypography.titleLg),
                    ),
                    AppButton.cancel(
                      size: AppButtonSize.compact,
                      icon: Icons.close,
                      label: 'Fermer',
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              const Expanded(child: MonDossierPage()),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // `Material` transparent : l'encre des CheckboxListTile ne doit pas être
    // masquée par le fond décoré du conteneur.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.folder_shared_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Candidater avec mon dossier',
                    style: AppTypography.labelMd,
                  ),
                ),
                Switch(
                  key: const ValueKey('candidature-switch'),
                  value: _enabled,
                  onChanged: _toggle,
                ),
              ],
            ),
            if (!_enabled)
              Text(
                'Partagez les pièces de votre dossier avec le propriétaire de ce '
                'bien, en un clic. Vous choisissez chaque document et pouvez '
                'retirer l\'accès à tout moment.',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            if (_enabled) ..._body(),
          ],
        ),
      ),
    );
  }

  List<Widget> _body() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_failed) {
      return [
        Text(
          'Impossible de charger votre dossier. Vous pouvez candidater '
          'sans dossier.',
          style: AppTypography.labelSm.copyWith(color: AppColors.error),
        ),
      ];
    }
    final summary = _summary;
    if (summary == null) return const [];
    return [
      const SizedBox(height: AppSpacing.xs),
      Text(
        summary.label,
        key: const ValueKey('candidature-summary'),
        style: AppTypography.labelSm.copyWith(
          color: AppColors.onSurfaceVariant,
        ),
      ),
      if (_choices.isEmpty) ...[
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Votre dossier est vide. Ajoutez vos documents une seule fois : ils '
          'seront réutilisables pour toutes vos candidatures. Vous pouvez aussi '
          'candidater sans dossier.',
          style: AppTypography.labelSm,
        ),
      ] else ...[
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Cochez les documents à partager avec le propriétaire de ce bien '
          '(aucun n\'est coché d\'office) :',
          style: AppTypography.labelSm,
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                selectionCounterLabel(_selected.length),
                key: const ValueKey('candidature-compteur'),
                style: AppTypography.labelMd,
              ),
            ),
            if (_selected.length < _choices.length)
              TextButton(
                key: const ValueKey('candidature-tout'),
                onPressed: _selectAll,
                child: const Text('Tout sélectionner'),
              )
            else
              TextButton(
                key: const ValueKey('candidature-aucun'),
                onPressed: _clearSelection,
                child: const Text('Tout désélectionner'),
              ),
          ],
        ),
        for (final c in _choices)
          CheckboxListTile(
            key: ValueKey('candidature-doc-${c.doc.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _selected.contains(c.doc.id),
            title: Text(
              c.typeLabel,
              style: AppTypography.bodyMd,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              c.doc.nomFichier,
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onChanged: (v) {
              setState(
                () => v == true
                    ? _selected.add(c.doc.id)
                    : _selected.remove(c.doc.id),
              );
              _emit();
            },
          ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('candidature-completer'),
          icon: const Icon(Icons.folder_open_outlined, size: 16),
          label: const Text('Ajouter des documents'),
          onPressed: _completer,
        ),
      ),
    ];
  }
}
