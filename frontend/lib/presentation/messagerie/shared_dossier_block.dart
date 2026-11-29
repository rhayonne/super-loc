import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/candidatures.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/coffre_document_viewer.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Rappel affiché au locataire : il n'existe pas de « Repartager ».
const String kDossierRepartagerInfo =
    'Pour partager de nouveau, envoyez une nouvelle candidature.';

/// Bloc **« Dossier partagé »** de la fiche d'une demande (messagerie).
///
/// - **Propriétaire** : liste en **lecture seule** des documents que le locataire
///   a choisi de partager pour CETTE candidature + visualisation (visualiseur
///   du coffre). Le serveur (RLS) ne renvoie que les consentements actifs d'une
///   demande non ignorée : ce bloc ne décide de rien.
/// - **Locataire** ([canRevoke]) : mêmes lignes + « Retirer » par document et
///   « Retirer l'accès » global — chacun après CONFIRMATION (le retrait n'est
///   pas annulable ici : pour repartager, il faut une nouvelle candidature).
///   Avec un SEUL document, « Retirer » et « Retirer l'accès » feraient la même
///   chose : seul « Retirer l'accès » est proposé.
/// Rien n'est affiché (bloc invisible) quand aucun document n'est partagé.
class SharedDossierBlock extends StatefulWidget {
  final int demandeId;
  final bool canRevoke;

  final Future<List<CandidatureDocument>> Function(int demandeId)? load;
  final Future<List<DocumentTypeRef>> Function()? loadTypes;
  final Future<void> Function(int candidatureDocumentId)? revoke;
  final Future<void> Function(int demandeId)? revokeAll;
  final Future<void> Function(BuildContext, DocumentLocataire)? view;

  const SharedDossierBlock({
    super.key,
    required this.demandeId,
    this.canRevoke = false,
    this.load,
    this.loadTypes,
    this.revoke,
    this.revokeAll,
    this.view,
  });

  @override
  State<SharedDossierBlock> createState() => _SharedDossierBlockState();
}

class _SharedDossierBlockState extends State<SharedDossierBlock> {
  List<CandidatureDocument> _items = const [];
  Map<String, String> _labels = const {};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await (widget.load ?? CandidaturesDatasource.listActive)(
          widget.demandeId);
      Map<String, String> labels = _labels;
      if (items.isNotEmpty && labels.isEmpty) {
        final types = await (widget.loadTypes ??
            DocumentsLocataireDatasource.listTypes)();
        labels = {for (final t in types) t.code: t.label};
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _labels = labels;
        _loading = false;
      });
    } catch (_) {
      // Bloc secondaire : en cas d'échec il reste simplement invisible.
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Demande confirmation avant un retrait (jamais d'effet au premier clic).
  Future<bool> _confirm({required String title, required String body}) =>
      showConfirmDialog(
        context,
        title: title,
        message: '$body\n\n$kDossierRepartagerInfo',
        confirmLabel: 'Retirer',
        destructive: true,
        // Rien n'est supprimé : on coupe un accès → cadenas, pas corbeille.
        confirmIcon: Icons.lock_outline,
        confirmKey: const ValueKey('dossier-confirmer-retrait'),
      );

  Future<void> _revokeDoc(CandidatureDocument c, String label) async {
    final ok = await _confirm(
      title: 'Retirer ce document ?',
      body: '« $label » ne sera plus visible par le propriétaire.',
    );
    if (!ok || !mounted) return;
    await _run(() => (widget.revoke ?? CandidaturesDatasource.revoke)(c.id));
  }

  Future<void> _revokeEverything() async {
    final ok = await _confirm(
      title: "Retirer l'accès ?",
      body: 'Le propriétaire ne verra plus aucun document de votre dossier '
          'pour cette demande.',
    );
    if (!ok || !mounted) return;
    await _run(() =>
        (widget.revokeAll ?? CandidaturesDatasource.revokeAll)(widget.demandeId));
  }

  /// Exécute le retrait ; le snackbar « Accès retiré. » n'apparaît que si le
  /// retrait a **réussi** (sinon : message d'échec, jamais de faux succès).
  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    var ok = false;
    try {
      await action();
      ok = true;
    } catch (_) {
      // L'échec est signalé ci-dessous (message, pas d'exception remontée).
    }
    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'Accès retiré.'
            : 'Impossible de retirer l\'accès. Réessayez.'),
      ));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _items.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('dossier-partage'),
      margin: const EdgeInsets.only(top: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_shared_outlined,
                  size: 18, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('Dossier partagé (${_items.length})',
                    style: AppTypography.labelMd),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            widget.canRevoke
                ? 'Ces documents sont visibles par le propriétaire de ce bien, '
                    'en lecture seule.'
                : 'Documents que le locataire a choisi de partager pour cette '
                    'candidature, en lecture seule.',
            style: AppTypography.labelSm
                .copyWith(color: AppColors.onSurfaceVariant),
          ),
          for (final c in _items) _row(c),
          if (widget.canRevoke) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton.delete(
              key: const ValueKey('dossier-retirer-tout'),
              size: AppButtonSize.compact,
              fullWidth: true,
              icon: Icons.lock_outline,
              label: 'Retirer l\'accès',
              onPressed: _busy ? null : _revokeEverything,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              kDossierRepartagerInfo,
              key: const ValueKey('dossier-repartager-info'),
              style: AppTypography.labelSm
                  .copyWith(color: AppColors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(CandidatureDocument c) {
    final doc = c.document!;
    final label = _labels[doc.typeCode] ?? doc.nomFichier;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: AppTypography.bodyMd,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ),
          TextButton(
            key: ValueKey('dossier-voir-${c.id}'),
            onPressed: () => (widget.view ?? _defaultView)(context, doc),
            child: const Text('Voir'),
          ),
          // Un seul document : « Retirer l'accès » (en bas) suffit.
          if (widget.canRevoke && _items.length > 1)
            TextButton(
              key: ValueKey('dossier-retirer-${c.id}'),
              onPressed: _busy ? null : () => _revokeDoc(c, label),
              child: const Text('Retirer'),
            ),
        ],
      ),
    );
  }

  static Future<void> _defaultView(BuildContext ctx, DocumentLocataire d) =>
      showCoffreDocumentViewer(ctx, d);
}
