import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/datasources/garants.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/presentation/widgets/coffre_document_viewer.dart';
import 'package:habitafrance/presentation/widgets/coffre_slot_tile.dart';
import 'package:habitafrance/presentation/widgets/profile_section_card.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Fichier choisi par l'utilisateur.
typedef PickedDossierFile = ({Uint8List bytes, String name});

/// « Mon dossier » : le coffre-fort de documents du locataire. Chaque pièce est
/// déposée **une seule fois** puis réutilisée (bail, candidatures).
///
/// Les dépendances sont injectables pour les tests ; par défaut elles passent
/// par [DocumentsLocataireDatasource].
class MonDossierPage extends StatefulWidget {
  final Future<List<DocumentTypeRef>> Function()? loadTypes;
  final Future<List<DocumentLocataire>> Function()? loadDocs;
  final Future<Map<int, String>> Function()? loadGarants;
  final Future<PickedDossierFile?> Function(BuildContext context)? pick;
  final Future<void> Function(
    DocumentTypeRef type,
    int? garantId,
    PickedDossierFile file,
  )?
  upload;
  final Future<void> Function(DocumentLocataire doc)? delete;

  const MonDossierPage({
    super.key,
    this.loadTypes,
    this.loadDocs,
    this.loadGarants,
    this.pick,
    this.upload,
    this.delete,
  });

  @override
  State<MonDossierPage> createState() => _MonDossierPageState();
}

class _MonDossierPageState extends State<MonDossierPage> {
  List<DossierSlot>? _slots;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final types =
          await (widget.loadTypes ?? DocumentsLocataireDatasource.listTypes)();
      final docs =
          await (widget.loadDocs ??
              () => DocumentsLocataireDatasource.listForLocataire(
                AuthService.currentUser!.id,
              ))();
      final garants = await (widget.loadGarants ?? _defaultGarants)();
      if (!mounted) return;
      setState(() {
        _error = null;
        _slots = buildDossierSlots(types: types, docs: docs, garants: garants);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static Future<Map<int, String>> _defaultGarants() async {
    final uid = AuthService.currentUser?.id;
    if (uid == null) return {};
    final list = await GarantsDatasource.activeByLocataire(uid);
    return {for (final g in list) g.id: g.displayName};
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _add(DossierSlot slot) async {
    final file = await (widget.pick ?? _defaultPick)(context);
    if (file == null || !mounted) return;
    final error = DocumentRules.validate(
      filename: file.name,
      size: file.bytes.length,
    );
    if (error != null) {
      _snack(error);
      return;
    }
    setState(() => _busy = true);
    try {
      if (widget.upload != null) {
        await widget.upload!(slot.type, slot.garantId, file);
      } else {
        await DocumentsLocataireDatasource.upload(
          type: slot.type,
          garantId: slot.garantId,
          bytes: file.bytes,
          filename: file.name,
        );
      }
      await _load();
    } catch (e) {
      if (mounted) _snack('Envoi impossible : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(DocumentLocataire doc) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Supprimer ce document ?',
      message:
          '« ${doc.nomFichier} » sera supprimé définitivement de votre dossier.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await (widget.delete ?? DocumentsLocataireDatasource.delete)(doc);
      await _load();
    } catch (e) {
      if (mounted) _snack('Suppression impossible : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Impossible de charger votre dossier.',
                style: AppTypography.bodyMd,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(onPressed: _load, child: const Text('Réessayer')),
            ],
          ),
        ),
      );
    }
    final slots = _slots;
    if (slots == null) return const Center(child: CircularProgressIndicator());

    final perso = slots.where((s) => s.garantId == null).toList();
    final garantIds = {
      for (final s in slots)
        if (s.garantId != null) s.garantId!: s.garantLabel ?? 'Garant',
    };
    final fournis = slots.where((s) => s.fourni).length;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text('Mon dossier', style: AppTypography.titleLg),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Déposez chaque document une seule fois : vous le réutilisez ensuite '
          'pour vos locations. $fournis / ${slots.length} fournis.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _PrivacyNote(),
        const SizedBox(height: AppSpacing.md),
        ProfileSectionCard(child: _slotList('Mes documents', perso)),
        for (final e in garantIds.entries) ...[
          const SizedBox(height: AppSpacing.md),
          ProfileSectionCard(
            child: _slotList(
              'Garant : ${e.value}',
              slots.where((s) => s.garantId == e.key).toList(),
            ),
          ),
        ],
        if (garantIds.isEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'Les documents d\'un garant apparaissent ici dès que vous '
            'enregistrez un garant (menu Documents › Garants).',
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _slotList(String title, List<DossierSlot> slots) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTypography.titleLg),
      const SizedBox(height: AppSpacing.xs),
      for (var i = 0; i < slots.length; i++) ...[
        if (i > 0) Divider(height: 1, color: AppColors.outlineVariant),
        CoffreSlotTile(
          slot: slots[i],
          busy: _busy,
          onView: (d) => showCoffreDocumentViewer(context, d),
          onAdd: () => _add(slots[i]),
          onDelete: _delete,
        ),
      ],
    ],
  );

  /// Sur mobile : appareil photo ou galerie ; ailleurs : sélecteur d'images.
  /// (Les PDF sont acceptés par la base et le stockage ; le sélecteur de
  /// fichiers PDF demande une dépendance supplémentaire — voir le rapport.)
  static Future<PickedDossierFile?> _defaultPick(BuildContext context) async {
    final picker = ImagePicker();
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    var source = ImageSource.gallery;
    if (mobile) {
      final choice = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
            ],
          ),
        ),
      );
      if (choice == null) return null;
      source = choice;
    }
    final x = await picker.pickImage(
      source: source,
      // Photos de téléphone (jusqu'à 25 Mo) : réduites avant l'envoi pour
      // tenir dans la limite de 10 Mo, sans perdre la lisibilité.
      maxWidth: 2400,
      maxHeight: 2400,
      imageQuality: 85,
    );
    if (x == null) return null;
    return (bytes: await x.readAsBytes(), name: x.name);
  }
}

class _PrivacyNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      border: Border(left: BorderSide(color: AppColors.primary, width: 3)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_outline, size: 18, color: AppColors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'Vos documents sont privés : vous seul les voyez. Le propriétaire '
            'de la chambre que vous louez peut les consulter (lecture seule) '
            'une fois l\'état des lieux d\'entrée signé, et jusqu\'à la fin '
            'de votre contrat (état des lieux de sortie finalisé).',
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );
}
