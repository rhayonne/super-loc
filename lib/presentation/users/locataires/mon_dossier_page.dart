import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/candidatures.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/datasources/garants.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/confirm_dialog.dart';
import 'package:habitafrance/presentation/widgets/coffre_document_viewer.dart';
import 'package:habitafrance/presentation/widgets/coffre_slot_tile.dart';
import 'package:habitafrance/presentation/widgets/profile_section_card.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/pdf_picker.dart';
import 'package:habitafrance/utils/safe_link.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Texte de confirmation de suppression d'un document du dossier. Si le
/// document est actuellement partagé avec un propriétaire, on le dit : il ne
/// sera plus accessible pour lui.
String deleteDocumentMessage(String nomFichier, {required bool shared}) {
  final base = '« $nomFichier » sera supprimé définitivement de votre dossier.';
  return shared
      ? '$base\n\nCe document est actuellement partagé avec un propriétaire : '
          'il ne sera plus accessible.'
      : base;
}

/// Site officiel où le locataire télécharge son PDF « dossier complet ».
const String kDossierFacileUrl = 'https://www.dossierfacile.logement.gouv.fr';

/// Confidentialité du bloc d'import DossierFacile — **exacte** vis-à-vis des
/// deux modes d'accès (comme [kDossierPrivacyText]) : le PDF suit les mêmes
/// règles que tout document du coffre, il n'y a pas de régime à part.
const String kDossierFacilePrivacyText =
    'Ce dossier contient des données sensibles (identité, revenus et, le cas '
    'échéant, celles de votre garant). Il reste dans votre coffre, visible de '
    'vous seul. Vous ne le partagez avec un propriétaire que dans une '
    'candidature — à vous de choisir, candidature par candidature, et vous '
    'pouvez retirer l\'accès à tout moment. Une fois votre état des lieux '
    'd\'entrée signé, le propriétaire de votre chambre peut consulter votre '
    'dossier jusqu\'à la fin du contrat.';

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

  /// Sélecteur de **PDF** (import DossierFacile). Défaut : [pickPdfFile].
  final Future<PickedDossierFile?> Function(BuildContext context)? pickPdf;

  /// Ouvre un lien externe (défaut : `launchUrl`). Injectable pour les tests.
  final Future<bool> Function(Uri url)? openUrl;

  /// Ce document est-il partagé dans une candidature active ? (défaut : lecture
  /// de `Candidature_Documents`). Best-effort : en cas d'échec, pas d'avertissement.
  final Future<bool> Function(DocumentLocataire doc)? isShared;

  const MonDossierPage({
    super.key,
    this.loadTypes,
    this.loadDocs,
    this.loadGarants,
    this.pick,
    this.pickPdf,
    this.openUrl,
    this.upload,
    this.delete,
    this.isShared,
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
    await _upload(slot, file);
  }

  /// Import du PDF DossierFacile : même chemin d'envoi que tout document du
  /// coffre, mais avec un sélecteur de PDF et un contrôle « c'est bien un PDF ».
  Future<void> _addDossierFacile(DossierSlot slot) async {
    PickedDossierFile? file;
    try {
      file = await (widget.pickPdf ?? _defaultPickPdf)(context);
    } on UnsupportedError {
      if (mounted) {
        _snack(
          'La sélection d\'un PDF n\'est pas encore disponible dans cette '
          'version de l\'application.',
        );
      }
      return;
    } catch (e) {
      if (mounted) _snack(userMessage(e, contexte: 'mon_dossier_upload'));
      return;
    }
    if (file == null || !mounted) return;
    if (DocumentRules.mimeFromFilename(file.name) != 'application/pdf' ||
        DocumentRules.sniffMime(file.bytes) != 'application/pdf') {
      _snack(
        'Choisissez le PDF « dossier complet » téléchargé depuis '
        'DossierFacile (fichier .pdf).',
      );
      return;
    }
    await _upload(slot, file);
  }

  Future<void> _upload(DossierSlot slot, PickedDossierFile file) async {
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
      if (mounted) _snack(userMessage(e, contexte: 'mon_dossier_upload'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDossierFacile() async {
    final uri = safeExternalUri(kDossierFacileUrl);
    if (uri == null) return;
    try {
      final ok =
          await (widget.openUrl ??
              (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
      if (!ok && mounted) {
        _snack('Impossible d\'ouvrir DossierFacile. Adresse : $kDossierFacileUrl');
      }
    } catch (_) {
      if (mounted) {
        _snack('Impossible d\'ouvrir DossierFacile. Adresse : $kDossierFacileUrl');
      }
    }
  }

  static Future<PickedDossierFile?> _defaultPickPdf(BuildContext context) =>
      pickPdfFile();

  Future<void> _delete(DocumentLocataire doc) async {
    // Avertit si le document est PARTAGÉ dans une candidature : le supprimer
    // retire l'accès du propriétaire. Best-effort (échec = pas d'avertissement).
    var partage = false;
    try {
      partage = await (widget.isShared ??
          (d) => CandidaturesDatasource.isDocumentShared(d.id))(doc);
    } catch (_) {/* avertissement facultatif */}
    if (!mounted) return;
    final ok = await showConfirmDialog(
      context,
      title: 'Supprimer ce document ?',
      message: deleteDocumentMessage(doc.nomFichier, shared: partage),
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await (widget.delete ?? DocumentsLocataireDatasource.delete)(doc);
      await _load();
    } catch (e) {
      if (mounted) _snack(userMessage(e, contexte: 'mon_dossier_delete'));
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

    // L'import DossierFacile a son propre bloc ; il est facultatif : hors de
    // « Mes documents » et du compteur « N / M fournis ».
    final dfSlot = slots
        .where((s) => s.garantId == null && s.type.isDossierFacile)
        .firstOrNull;
    final obligatoires = slots.where((s) => !s.type.isDossierFacile).toList();
    final perso = obligatoires.where((s) => s.garantId == null).toList();
    final garantIds = {
      for (final s in slots)
        if (s.garantId != null) s.garantId!: s.garantLabel ?? 'Garant',
    };
    final fournis = obligatoires.where((s) => s.fourni).length;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        // Pas de titre « Mon dossier » ici : la barre du dessus (AppTopBar de
        // Documents, ou l'en-tête du pop-up de candidature) le porte déjà.
        Text(
          'Déposez chaque document une seule fois : vous le réutilisez ensuite '
          'pour vos locations. $fournis / ${obligatoires.length} fournis.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _PrivacyNote(),
        const SizedBox(height: AppSpacing.md),
        ProfileSectionCard(child: _slotList('Mes documents', perso)),
        if (dfSlot != null) ...[
          const SizedBox(height: AppSpacing.md),
          ProfileSectionCard(child: _dossierFacileCard(dfSlot)),
        ],
        for (final e in garantIds.entries) ...[
          const SizedBox(height: AppSpacing.md),
          ProfileSectionCard(
            child: _slotList(
              'Garant : ${e.value}',
              obligatoires.where((s) => s.garantId == e.key).toList(),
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

  /// Bloc « Importer mon DossierFacile » : explication, lien officiel, et la
  /// case du PDF (mêmes boutons Ajouter / Remplacer / supprimer que le reste).
  Widget _dossierFacileCard(DossierSlot slot) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Importer mon DossierFacile', style: AppTypography.titleLg),
      const SizedBox(height: AppSpacing.xs),
      Text(
        'Vous avez déjà un dossier sur DossierFacile ? Téléchargez le PDF '
        '« dossier complet » depuis votre espace DossierFacile, puis importez-le '
        'ici. Vous restez maître du partage : il n\'est transmis à un '
        'propriétaire que si vous le choisissez dans une candidature.',
        style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
      ),
      const SizedBox(height: AppSpacing.sm),
      Align(
        alignment: Alignment.centerLeft,
        child: AppButton.document(
          label: 'Ouvrir DossierFacile',
          icon: Icons.open_in_new,
          size: AppButtonSize.small,
          onPressed: _openDossierFacile,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      CoffreSlotTile(
        slot: slot,
        busy: _busy,
        onView: (d) => showCoffreDocumentViewer(context, d),
        onAdd: () => _addDossierFacile(slot),
        onDelete: _delete,
      ),
      const SizedBox(height: AppSpacing.xs),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 16, color: AppColors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              kDossierFacilePrivacyText,
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    ],
  );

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

/// Confidentialité du dossier — **exacte** vis-à-vis des deux modes d'accès :
/// partage choisi à la candidature (F2, révocable) puis accès du propriétaire
/// de la chambre après la signature de l'état des lieux d'entrée (F1).
const String kDossierPrivacyText =
    'Vos documents ne sont visibles que de vous. Vous choisissez ceux que vous '
    'partagez avec un propriétaire quand vous candidatez (vous pouvez retirer '
    'l\'accès à tout moment). Une fois votre état des lieux d\'entrée signé, '
    'le propriétaire de votre chambre peut consulter votre dossier jusqu\'à la '
    'fin du contrat.';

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
            kDossierPrivacyText,
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );
}
