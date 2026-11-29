import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/datasources/garants.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/coffre_document_viewer.dart';
import 'package:habitafrance/presentation/widgets/coffre_slot_tile.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Vue **lecture seule** du dossier d'un locataire pour son bailleur.
/// Le serveur décide de ce qui est visible (RLS) : hors contrat actif ou après
/// l'état des lieux de sortie finalisé, la liste revient vide.
Future<void> showDossierLocataireDialog(
  BuildContext context, {
  required String locataireId,
  String? locataireNom,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
        child: DossierLocataireView(
          locataireId: locataireId,
          locataireNom: locataireNom,
        ),
      ),
    ),
  );
}

class DossierLocataireView extends StatefulWidget {
  final String locataireId;
  final String? locataireNom;
  final Future<List<DocumentTypeRef>> Function()? loadTypes;
  final Future<List<DocumentLocataire>> Function(String locataireId)? loadDocs;

  const DossierLocataireView({
    super.key,
    required this.locataireId,
    this.locataireNom,
    this.loadTypes,
    this.loadDocs,
  });

  @override
  State<DossierLocataireView> createState() => _DossierLocataireViewState();
}

class _DossierLocataireViewState extends State<DossierLocataireView> {
  late final Future<List<DossierSlot>> _future = _load();

  Future<List<DossierSlot>> _load() async {
    final types = await (widget.loadTypes ?? DocumentsLocataireDatasource.listTypes)();
    final docs = await (widget.loadDocs ??
        DocumentsLocataireDatasource.listForLocataire)(widget.locataireId);
    // Libellés des garants : seulement ceux qui ont un document visible.
    final garantIds = {for (final d in docs) if (d.garantId != null) d.garantId!};
    final garants = <int, String>{};
    if (garantIds.isNotEmpty && widget.loadDocs == null) {
      try {
        for (final g in await GarantsDatasource.byIds(garantIds.toList())) {
          garants[g.id] = g.displayName;
        }
      } catch (_) {
        // best-effort : sans libellé de garant, les documents s'affichent
        // sous un intitulé générique ; la liste elle-même reste complète.
      }
    }
    for (final id in garantIds) {
      garants.putIfAbsent(id, () => 'Garant');
    }
    // Vue bailleur : on ne montre que ce qui a été fourni.
    return buildDossierSlots(types: types, docs: docs, garants: garants)
        .where((s) => s.fourni)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.locataireNom == null || widget.locataireNom!.isEmpty
                      ? 'Dossier du locataire'
                      : 'Dossier de ${widget.locataireNom}',
                  style: AppTypography.titleLg,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppButton.cancel(
                label: 'Fermer',
                icon: Icons.close,
                size: AppButtonSize.compact,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<DossierSlot>>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(
                  child: Text('Impossible de charger le dossier.',
                      style: AppTypography.bodyMd),
                );
              }
              final slots = snap.data ?? const [];
              if (slots.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'Aucun document accessible pour le moment : le locataire n\'en a '
                      'pas encore fourni, ou l\'état des lieux d\'entrée n\'est '
                      'pas encore signé. Le dossier reste consultable jusqu\'à la '
                      'fin du contrat.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMd
                          .copyWith(color: AppColors.onSurfaceVariant),
                    ),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                children: [
                  for (final s in slots)
                    CoffreSlotTile(
                      slot: s,
                      onView: (d) => showCoffreDocumentViewer(context, d),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
