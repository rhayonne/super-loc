import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Ouvre un document du coffre en lecture. Les octets sont téléchargés avec la
/// session (la RLS est revérifiée à chaque ouverture) et jamais mis en cache :
/// image → `Image.memory`, PDF → aperçu `printing`.
Future<void> showCoffreDocumentViewer(
  BuildContext context,
  DocumentLocataire doc, {
  Future<Uint8List?> Function(String ref)? download,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 720),
        child: _Viewer(doc: doc, download: download ?? StorageService.downloadBytes),
      ),
    ),
  );
}

class _Viewer extends StatefulWidget {
  final DocumentLocataire doc;
  final Future<Uint8List?> Function(String ref) download;
  const _Viewer({required this.doc, required this.download});

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late final Future<Uint8List?> _bytes = widget.download(widget.doc.ref);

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
                  widget.doc.nomFichier,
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
          child: FutureBuilder<Uint8List?>(
            future: _bytes,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snap.data;
              if (snap.hasError || data == null) {
                return Center(
                  child: Text(
                    'Document indisponible : le fichier est introuvable.',
                    style: AppTypography.bodyMd
                        .copyWith(color: AppColors.onSurfaceVariant),
                  ),
                );
              }
              if (widget.doc.isPdf) {
                return LegacyMaterialScope(
                  child: PdfPreview(
                    build: (_) async => data,
                    canChangePageFormat: false,
                    canChangeOrientation: false,
                    canDebug: false,
                  ),
                );
              }
              return InteractiveViewer(
                child: Image.memory(data, fit: BoxFit.contain),
              );
            },
          ),
        ),
      ],
    );
  }
}
