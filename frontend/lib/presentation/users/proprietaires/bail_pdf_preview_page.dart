import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/datasources/signatures.dart';
import 'package:habitafrance/data/models/etat_de_lieux.dart';
import 'package:habitafrance/data/models/garant.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/data/models/edl_readiness.dart';
import 'package:habitafrance/presentation/widgets/bail_adresse_banner.dart';
import 'package:habitafrance/presentation/widgets/bail_avertissements_banner.dart';
import 'package:habitafrance/presentation/widgets/complete_address_dialog.dart';
import 'package:habitafrance/presentation/widgets/document_pdf_button.dart';
import 'package:habitafrance/presentation/widgets/bail_signature_flow.dart'
    show showBailSignatureOutcomeDialog;
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/signature_pad.dart';
import 'acte_caution_pdf_builder.dart';
import 'bail_pdf_builder.dart';
import 'bail_pdf_data.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Page de prévisualisation et d'impression du contrat de bail.
///
/// Layout standard : AppBar (titre + retour) · barre de boutons juste en
/// dessous · PdfPreview plein écran sans barre native.
///
/// Si [readOnly] est faux et que le [role] courant n'a pas encore signé, une
/// action « Confirmer ma signature » est proposée dans la barre. Une fois le
/// bail signé par les deux parties, il est verrouillé (consultation seule).
class BailPdfPreviewPage extends StatefulWidget {
  final EtatDesLieuxModel edl;

  /// Rôle de l'utilisateur courant (`proprietaire` = bailleur, `locataire`).
  final String role;

  /// Mode consultation seule (aucune signature proposée). Utilisé quand le bail
  /// est déjà entièrement signé (« Visualiser le bail »).
  final bool readOnly;

  /// Navigation vers « Finances » proposée dans le message de confirmation une
  /// fois les échéances créées. Optionnelle : sans elle, le message renvoie
  /// seulement vers la rubrique Finances (le bouton n'est pas affiché).
  final VoidCallback? onVoirFinances;

  /// Mode « relecture avant signature » (flux « Signer » : `ensureBailSignature`).
  /// L'aperçu ne **signe rien** : une barre inférieure propose « Confirmer ma
  /// signature » (pop `true`) ou « Annuler » (pop `false`), et c'est l'appelant
  /// qui enregistre la signature après confirmation. Même patron que
  /// `EdlPdfPreviewPage(enableSign: true)`.
  final bool confirmSignatureMode;

  const BailPdfPreviewPage({
    super.key,
    required this.edl,
    this.role = 'proprietaire',
    this.readOnly = false,
    this.onVoirFinances,
    this.confirmSignatureMode = false,
  });

  @override
  State<BailPdfPreviewPage> createState() => _BailPdfPreviewPageState();
}

class _BailPdfPreviewPageState extends State<BailPdfPreviewPage> {
  late Future<BailPdfData> _dataFuture;
  bool _signing = false;
  // Portée d'impression (bail individuel) : tout / chambre / parties communes.
  BailPdfScope _scope = BailPdfScope.complet;

  @override
  void initState() {
    super.initState();
    _dataFuture = BailPdfData.fromEdl(widget.edl);
  }

  /// Appose la signature de l'utilisateur courant sur le bail puis recharge les
  /// données (la signature + sa date apparaissent alors dans le PDF).
  Future<void> _confirmSignature(BailPdfData data) async {
    if (_signing) return;
    setState(() => _signing = true);
    try {
      String? sigUrl = await SignaturesDatasource.getSavedUrl();
      if (!mounted) return;
      if (sigUrl == null) {
        final res = await showSignatureDialog(context);
        if (res == null || !mounted) return;
        sigUrl = res.url;
      }
      await EtatDesLieuxDatasource.setBailSignature(
        id: data.edl.id,
        role: widget.role,
        signatureUrl: sigUrl,
      );
      final fresh = await EtatDesLieuxDatasource.findById(data.edl.id);
      if (!mounted) return;
      setState(() {
        _dataFuture = BailPdfData.fromEdl(fresh ?? data.edl);
      });
      // Remplace l'ancien snackbar fugace : dit ce qui se passe ensuite (qui
      // doit encore signer / dépôt + N loyers créés) avec un lien vers Finances.
      await showBailSignatureOutcomeDialog(
        context,
        edlId: data.edl.id,
        role: widget.role,
        onVoirFinances: widget.onVoirFinances == null
            ? null
            : () {
                Navigator.of(context).pop(); // ferme l'aperçu du bail
                widget.onVoirFinances!();
              },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible d\'enregistrer la signature. ${userMessage(e)}'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _signing = false);
    }
  }

  /// Raccourci « Compléter mon adresse » : édite l'adresse de l'utilisateur
  /// courant dans un diálogo, puis recharge le bail (la signature se débloque
  /// sans quitter l'aperçu). La règle « pas de signature sans adresse » reste.
  Future<void> _completeAddress() async {
    final saved = await showCompleteAddressDialog(
      context,
      isLocataire: widget.role != 'proprietaire',
    );
    if (!saved || !mounted) return;
    setState(() {
      _dataFuture = BailPdfData.fromEdl(widget.edl);
    });
  }

  VoidCallback? _completeAddressFor(BailPdfData data) =>
      data.ownAddressMissingFor(AuthService.currentUser?.id)
      ? _completeAddress
      : null;

  Future<void> _print(BailPdfData data) async {
    final pdf = await BailPdfBuilder(data).build(scope: _scope);
    await Printing.layoutPdf(
      onLayout: (_) => pdf.save(),
      name: 'bail_${data.edl.id}.pdf',
    );
  }

  Future<void> _download(BailPdfData data) async {
    final pdf = await BailPdfBuilder(data).build(scope: _scope);
    await Printing.sharePdf(
      bytes: await pdf.save(),
      filename: 'bail_${data.edl.id}.pdf',
    );
  }

  /// Ouvre l'aperçu de l'acte de cautionnement : directement s'il n'y a qu'un
  /// garant, sinon après avoir demandé lequel.
  Future<void> _openActeCaution(BailPdfData data) async {
    var garant = data.garants.first;
    if (data.garants.length > 1) {
      final choisi = await showDialog<GarantModel>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Acte de cautionnement — quel garant ?'),
          children: [
            for (final g in data.garants)
              SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(g),
                child: Text(g.displayName),
              ),
          ],
        ),
      );
      if (choisi == null || !mounted) return;
      garant = choisi;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ActeCautionPdfPreviewPage(
          data: ActeCautionData.fromBail(data, garant),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contrat de bail')),
      body: FutureBuilder<BailPdfData>(
        future: _dataFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 48, color: AppColors.error),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Impossible de générer le bail :',
                      style: AppTypography.titleLg,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(userMessage(snapshot.error!), style: AppTypography.bodyMd),
                  ],
                ),
              ),
            );
          }

          final data = snapshot.data!;
          // Impression bloquée tant qu'un garant requis n'est pas enregistré.
          final blocked = data.garantManquant;
          // Signature proposée si non verrouillé et que le rôle n'a pas signé.
          // (En mode relecture, la confirmation vit dans la barre inférieure.)
          // Adresse d'une partie manquante (art. 3 du bail : le contrat doit
          // identifier le domicile des deux parties) : signature bloquée.
          final addressMsg = adresseManquanteMessage(data.adresseManquante);
          final canSign =
              !widget.readOnly &&
              !widget.confirmSignatureMode &&
              !data.edl.bailSignedBy(widget.role) &&
              !blocked &&
              addressMsg == null;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Barre de boutons ─────────────────────────────────────────
              _ActionBar(
                enabled: !blocked,
                onPrint: () => _print(data),
                onDownload: () => _download(data),
                onSign: canSign ? () => _confirmSignature(data) : null,
                signing: _signing,
                onActeCaution: data.garants.isEmpty
                    ? null
                    : () => _openActeCaution(data),
              ),
              if (blocked) const _GarantBlockedBanner(),
              // Le locataire qui voit « Signer » grisé doit savoir pourquoi
              // (le bandeau ci-dessous est réservé au bailleur sinon).
              if (widget.role != 'proprietaire' &&
                  !widget.readOnly &&
                  !data.edl.bailSignedBy(widget.role))
                BailAdresseBanner(
                  message: addressMsg,
                  onComplete: _completeAddressFor(data),
                ),
              // Avertissements destinés au BAILLEUR (adresse manquante, DPE) :
              // le locataire qui relit le bail ne peut rien y corriger.
              if (widget.role == 'proprietaire') ...[
                // Adresse d'une partie manquante (bloque la signature).
                BailAdresseBanner(
                  message: addressMsg,
                  onComplete: _completeAddressFor(data),
                ),
                // Avertissement non bloquant : DPE de l'immeuble non renseigné.
                BailAvertissementsBanner(
                  avertissements: EdlReadiness.avertissements(
                    dpeClasse: data.immeuble.dpeClasse,
                  ),
                ),
              ],
              // ── Portée d'impression (bail individuel avec parties communes) ──
              if (data.hasPartiesCommunes)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<BailPdfScope>(
                      segments: const [
                        ButtonSegment(
                          value: BailPdfScope.complet,
                          label: Text('Complet'),
                        ),
                        ButtonSegment(
                          value: BailPdfScope.chambre,
                          label: Text('Chambre'),
                        ),
                        ButtonSegment(
                          value: BailPdfScope.communes,
                          label: Text('Parties communes'),
                        ),
                      ],
                      selected: {_scope},
                      onSelectionChanged: (s) =>
                          setState(() => _scope = s.first),
                    ),
                  ),
                ),
              // ── Prévisualisation PDF ─────────────────────────────────────
              Expanded(
                // printing (PdfPreview) lit `flutter/material` : barre
                // d'actions, fond et ombre des pages suivent le thème
                // legacy de l'app.
                child: LegacyMaterialScope(
                  child: PdfPreview(
                    key: ValueKey('${data.edl.id}_$_scope'),
                    build: (format) async {
                      final pdf = await BailPdfBuilder(
                        data,
                      ).build(scope: _scope);
                      return pdf.save();
                    },
                    allowPrinting: false,
                    allowSharing: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    pdfFileName: 'bail_${data.edl.id}.pdf',
                    previewPageMargin: const EdgeInsets.all(AppSpacing.md),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: widget.confirmSignatureMode
          ? FutureBuilder<BailPdfData>(
              future: _dataFuture,
              builder: (_, snap) => BailSignatureConfirmBar(
                // Garant requis ou adresse d'une partie manquants : le bail
                // ne peut pas être signé.
                canConfirm:
                    snap.hasData &&
                    !snap.data!.garantManquant &&
                    adresseManquanteMessage(snap.data!.adresseManquante) ==
                        null,
                blockedMessage: snap.hasData
                    ? adresseManquanteMessage(snap.data!.adresseManquante)
                    : null,
                onCompleteAddress: snap.hasData
                    ? _completeAddressFor(snap.data!)
                    : null,
                onConfirm: () => Navigator.of(context).pop(true),
                onCancel: () => Navigator.of(context).pop(false),
              ),
            )
          : null,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// Barre inférieure du mode « relecture avant signature » : « Annuler » (ne
/// signe rien) · « Confirmer ma signature ». Publique pour être testée.
///
/// [blockedMessage] : raison affichée au-dessus des boutons quand la signature
/// est impossible (ex. « Adresse manquante : … à compléter dans Mon Profil ») ;
/// à fournir avec `canConfirm: false`.
class BailSignatureConfirmBar extends StatelessWidget {
  final bool canConfirm;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final String? blockedMessage;

  /// Raccourci « Compléter mon adresse » : seulement si l'adresse qui manque
  /// est celle de l'utilisateur courant.
  final VoidCallback? onCompleteAddress;

  const BailSignatureConfirmBar({
    super.key,
    required this.canConfirm,
    required this.onConfirm,
    required this.onCancel,
    this.blockedMessage,
    this.onCompleteAddress,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (blockedMessage != null) ...[
              Row(
                children: [
                  Icon(
                    Icons.home_work_outlined,
                    size: 20,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      blockedMessage!,
                      style: AppTypography.bodyMd.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (onCompleteAddress != null)
                  AppButton.primary(
                    key: const ValueKey('bail-completer-adresse-bar'),
                    label: 'Compléter mon adresse',
                    icon: Icons.edit_location_alt_outlined,
                    onPressed: onCompleteAddress,
                  ),
                AppButton.cancel(
                  label: 'Annuler',
                  icon: Icons.close,
                  onPressed: onCancel,
                ),
                AppButton.save(
                  label: 'Confirmer ma signature',
                  icon: Icons.draw_outlined,
                  onPressed: canConfirm ? onConfirm : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Barre d'actions standard : Imprimer + Télécharger.
/// Utilisée par BailPdfPreviewPage et EdlPdfPreviewPage.
class _ActionBar extends StatelessWidget {
  final VoidCallback onPrint;
  final VoidCallback onDownload;
  final bool enabled;

  /// Si non nul, affiche un bouton « Confirmer ma signature ».
  final VoidCallback? onSign;
  final bool signing;

  /// Si non nul (bail avec garants), affiche « Acte de caution ».
  final VoidCallback? onActeCaution;

  const _ActionBar({
    required this.onPrint,
    required this.onDownload,
    this.enabled = true,
    this.onSign,
    this.signing = false,
    this.onActeCaution,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor, width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (onSign != null)
            AppButton.save(
              label: 'Confirmer ma signature',
              icon: Icons.draw_outlined,
              isBusy: signing,
              onPressed: signing ? null : onSign,
            ),
          AppButton.document(
            icon: Icons.print_outlined,
            label: 'Imprimer',
            onPressed: enabled ? onPrint : null,
          ),
          AppButton.document(
            icon: Icons.download_outlined,
            label: 'Télécharger',
            onPressed: enabled ? onDownload : null,
          ),
          if (onActeCaution != null)
            DocumentPdfButton(
              label: 'Acte de caution',
              onPressed: onActeCaution,
            ),
        ],
      ),
    );
  }
}

/// Bandeau d'avertissement : impression bloquée car le bail nécessite un garant
/// qui n'a pas encore été enregistré par le locataire.
class _GarantBlockedBanner extends StatelessWidget {
  const _GarantBlockedBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(
            Icons.gpp_maybe_outlined,
            size: 20,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              "Ce bail nécessite un garant. L'impression sera possible une fois "
              "qu'au moins un garant aura été enregistré par le locataire.",
              style: AppTypography.bodyMd.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
