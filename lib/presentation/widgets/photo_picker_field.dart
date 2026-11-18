import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/presentation/widgets/private_image.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Campo de seleção e upload de fotos com miniaturas e seleção de foto principal.
/// - Desktop/Web: abre o explorador de arquivos (múltipla seleção).
/// - Mobile (iOS/Android): pergunta entre câmera e galeria.
/// As fotos são enviadas ao Supabase Storage e as URLs retornadas via [onChanged].
/// A estrela em cada miniatura define/remove a foto principal via [onMainPhotoChanged].
class PhotoPickerField extends StatefulWidget {
  final List<String> initialPhotos;
  final String? initialMainPhoto;
  final void Function(List<String>) onChanged;
  final void Function(String?)? onMainPhotoChanged;

  /// Subpasta dentro do bucket 'photos': 'immeubles' ou 'chambres'.
  final String folder;

  const PhotoPickerField({
    super.key,
    required this.folder,
    required this.onChanged,
    this.onMainPhotoChanged,
    this.initialPhotos = const [],
    this.initialMainPhoto,
  });

  @override
  State<PhotoPickerField> createState() => _PhotoPickerFieldState();
}

class _PhotoPickerFieldState extends State<PhotoPickerField> {
  final _picker = ImagePicker();
  final List<String> _urls = [];
  String? _mainPhoto;
  bool _uploading = false;
  String? _errorMsg;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _urls.addAll(widget.initialPhotos);
    _mainPhoto = widget.initialMainPhoto;
  }

  // ── Interação ──────────────────────────────────────────────────────────────

  Future<void> _onAddTap() async {
    setState(() => _errorMsg = null);
    if (_isMobile) {
      await _showSourceSheet();
    } else {
      final images = await _picker.pickMultiImage();
      await _uploadAll(images);
    }
  }

  Future<void> _showSourceSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.borderXxl),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.outlineVariant,
                borderRadius: AppRadius.borderFull,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choisir depuis la galerie'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    if (source == ImageSource.camera) {
      final image = await _picker.pickImage(source: ImageSource.camera);
      if (image != null) await _uploadAll([image]);
    } else {
      final images = await _picker.pickMultiImage();
      await _uploadAll(images);
    }
  }

  Future<void> _uploadAll(List<XFile> images) async {
    if (images.isEmpty) return;
    setState(() => _uploading = true);
    try {
      for (final image in images) {
        final bytes = await image.readAsBytes();
        final url = await StorageService.upload(
          bytes: bytes,
          filename: image.name,
          folder: widget.folder,
        );
        if (!mounted) return;
        setState(() => _urls.add(url));
        widget.onChanged(List.from(_urls));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg =
            'Téléversement impossible. ${userMessage(e, contexte: 'upload photo')}');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _remove(int index) async {
    // Le fichier est effacé du stockage tout de suite : on demande d'abord.
    final ok = await showConfirmDialog(
      context,
      title: 'Retirer cette photo ?',
      message: 'La photo sera retirée et supprimée définitivement. '
          'Cette action est irréversible.',
      confirmLabel: 'Retirer',
      destructive: true,
    );
    if (!ok || !mounted || index >= _urls.length) return;
    final url = _urls[index];
    setState(() {
      _urls.removeAt(index);
      if (_mainPhoto == url) {
        _mainPhoto = null;
        widget.onMainPhotoChanged?.call(null);
      }
    });
    widget.onChanged(List.from(_urls));
    StorageService.delete(url).ignore();
  }

  void _toggleMainPhoto(String url) {
    final next = (_mainPhoto == url) ? null : url;
    setState(() => _mainPhoto = next);
    widget.onMainPhotoChanged?.call(next);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _uploading ? null : _onAddTap,
          icon: _uploading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_photo_alternate_outlined),
          label: Text(_uploading ? 'Téléversement…' : 'Ajouter des photos'),
        ),
        if (_errorMsg != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _errorMsg!,
            style: AppTypography.labelSm.copyWith(color: AppColors.error),
          ),
        ],
        if (_urls.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Appuyez sur ★ pour définir la photo principale',
            style: AppTypography.labelSm
                .copyWith(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: List.generate(
              _urls.length,
              (i) => _Thumbnail(
                url: _urls[i],
                isMain: _urls[i] == _mainPhoto,
                onRemove: () => _remove(i),
                onToggleMain: () => _toggleMainPhoto(_urls[i]),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Thumbnail extends StatelessWidget {
  final String url;
  final bool isMain;
  final VoidCallback onRemove;
  final VoidCallback onToggleMain;

  const _Thumbnail({
    required this.url,
    required this.isMain,
    required this.onRemove,
    required this.onToggleMain,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            borderRadius: AppRadius.borderMd,
            border: Border.all(
              color: isMain ? AppColors.primary : AppColors.outlineVariant,
              width: isMain ? 2 : 1,
            ),
            color: AppColors.surfaceContainerLow,
          ),
          child: ClipRRect(
            borderRadius: AppRadius.borderMd,
            child: PrivateImage(ref: url, fit: BoxFit.cover),
          ),
        ),
        // Botão remover (canto superior direito) — zone tactile 44 px autour
        // d'un disque visuel de 24 px.
        Positioned(
          top: 0,
          right: 0,
          child: _PhotoAction(
            tooltip: 'Retirer cette photo',
            onTap: onRemove,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: AppColors.error,
                shape: BoxShape.circle,
              ),
              // Jamais `Colors.white` sur un accent : `onError` suit le thème.
              child: Icon(Icons.close, size: 16, color: AppColors.onError),
            ),
          ),
        ),
        // Botão foto principal (canto inferior esquerdo) — focalisable.
        Positioned(
          bottom: 0,
          left: 0,
          child: _PhotoAction(
            tooltip: isMain
                ? 'Photo principale (toucher pour retirer)'
                : 'Définir comme photo principale',
            onTap: onToggleMain,
            child: Icon(
              isMain ? Icons.star_rounded : Icons.star_border_rounded,
              size: 24,
              // Posée sur une PHOTO : blanc + ombre (exception documentée).
              color: isMain ? AppColors.secondary : Colors.white,
              shadows: const [
                Shadow(color: Colors.black54, blurRadius: 6),
              ],
            ),
          ),
        ),
        // Badge "Principal" quando selecionada
        if (isMain)
          Positioned(
            bottom: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: AppRadius.borderFull,
              ),
              child: Text(
                'Principal',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onPrimary,
                  fontSize: 9,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Action ronde posée sur une vignette : **zone tactile 44 px**, infobulle,
/// libellé pour les lecteurs d'écran et focus clavier ([InkResponse]).
class _PhotoAction extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;
  const _PhotoAction({
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
