import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/presentation/widgets/candidature_dialog.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Pop-up **« Entrer en contact »** (locataire → propriétaire), partagé par la
/// fiche chambre **et** la fiche immeuble. En-tête avec le nom du propriétaire,
/// **avertissement** des données partagées (toujours affiché), zone de saisie
/// du message, boutons **Annuler / Envoyer** (standards du thème). À l'envoi :
/// crée la demande + envoie le premier message (plus d'acceptation).
///
/// [chambreId]/[chambreName] optionnels : contact au niveau de l'immeuble
/// (annonce d'immeuble) quand ils sont nuls. [onSent] est appelé après succès.
Future<void> showContactDialog(
  BuildContext context, {
  required UsersClient profile,
  required int immeubleId,
  required String immeubleName,
  int? chambreId,
  String? chambreName,
  VoidCallback? onSent,
}) async {
  final outcome = await showDialog<ContactOutcome>(
    context: context,
    builder: (ctx) => ContactDialog(
      profile: profile,
      immeubleId: immeubleId,
      immeubleName: immeubleName,
      chambreName: chambreName,
      // L'envoi vit DANS le dialogue : il reste ouvert tant que ça n'a pas
      // réussi, pour que le texte et la sélection de documents ne se perdent
      // jamais sur un échec réseau (B2).
      send: (message, documentIds) =>
          DemandesContactDatasource.createWithMessage(
        locataireId: profile.id,
        immeubleId: immeubleId,
        chambreId: chambreId,
        message: message,
        documentIds: documentIds,
      ),
    ),
  );
  if (outcome == null) return; // annulé : rien n'est parti
  onSent?.call();
  if (!context.mounted) return;
  final texte = switch (outcome) {
    ContactOutcome.sent => 'Votre message a été envoyé au propriétaire.',
    ContactOutcome.sentWithDocuments =>
      'Votre candidature a été envoyée avec ses documents.',
    // Le message est parti, aucun document n'est partagé (sans risque).
    ContactOutcome.sentWithoutShare => "Message envoyé, mais votre dossier n'a "
        "pas pu être partagé. Aucun document n'a été transmis.",
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
}

/// Issue d'un envoi réussi, renvoyée par [ContactDialog] à `showContactDialog`.
enum ContactOutcome { sent, sentWithDocuments, sentWithoutShare }

/// Contenu du pop-up « Entrer en contact ». Public pour être testable (les
/// callbacks [send]/[loadProprioNom]/[loadTypes]/[loadDocs] remplacent le
/// réseau) ; en production on passe par [showContactDialog].
class ContactDialog extends StatefulWidget {
  final UsersClient profile;
  final int immeubleId;
  final String immeubleName;
  final String? chambreName;

  /// Envoie la demande + le premier message. Lève en cas d'échec ; le dialogue
  /// reste alors ouvert avec l'erreur en ligne.
  final Future<void> Function(String message, List<int> documentIds) send;

  /// Nom du propriétaire (en-tête). Défaut : lecture en base. Best-effort.
  final Future<String?> Function(int immeubleId)? loadProprioNom;

  /// Remplacent la lecture du dossier du locataire (tests).
  final Future<List<DocumentTypeRef>> Function()? loadTypes;
  final Future<List<DocumentLocataire>> Function(String locataireId)? loadDocs;

  const ContactDialog({
    super.key,
    required this.profile,
    required this.immeubleId,
    required this.immeubleName,
    required this.chambreName,
    required this.send,
    this.loadProprioNom,
    this.loadTypes,
    this.loadDocs,
  });

  @override
  State<ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<ContactDialog> {
  bool _loading = false;

  /// Erreur d'envoi affichée **dans** le dialogue (jamais perdue dans un
  /// snackbar derrière la barrière modale).
  String? _error;
  final _msgCtrl = TextEditingController();
  String? _proprioNom;
  CandidatureSelection _candidature = const CandidatureSelection();

  /// Dernier texte pré-rempli par la candidature : on ne l'écrase/retire que
  /// s'il n'a pas été modifié par le locataire.
  String? _prefill;

  void _onCandidature(CandidatureSelection sel) {
    final msg = candidatureDefaultMessage(
        chambreName: widget.chambreName, immeubleName: widget.immeubleName);
    setState(() {
      if (sel.enabled && _msgCtrl.text.trim().isEmpty) {
        _msgCtrl.text = msg;
        _prefill = msg;
      } else if (!sel.enabled && _prefill != null && _msgCtrl.text == _prefill) {
        _msgCtrl.clear();
        _prefill = null;
      }
      _candidature = sel;
    });
  }

  @override
  void initState() {
    super.initState();
    _loadProprio();
  }

  Future<void> _loadProprio() async {
    // Best-effort : le nom n'est qu'un confort d'en-tête, son échec ne doit
    // ni bloquer l'envoi ni lever dans une zone non attendue.
    try {
      final nom = await (widget.loadProprioNom ??
          DemandesContactDatasource.proprietaireNom)(widget.immeubleId);
      if (mounted) setState(() => _proprioNom = nom);
    } catch (_) {/* en-tête générique « Propriétaire de l'annonce » */}
  }

  Future<void> _envoyer() async {
    final texte = _msgCtrl.text;
    final ids = _candidature.documentIds;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.send(texte, ids);
      if (!mounted) return;
      Navigator.of(context).pop(ids.isEmpty
          ? ContactOutcome.sent
          : ContactOutcome.sentWithDocuments);
    } on CandidatureShareException {
      // Le message est parti ; seul le partage du dossier a échoué.
      if (!mounted) return;
      Navigator.of(context).pop(ContactOutcome.sentWithoutShare);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userMessage(e, contexte: 'contact_dialog');
      });
    }
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: AppRadius.borderLg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          // Défilable : sur petit écran le contenu + le clavier dépasseraient
          // sinon (multiplateforme).
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.contact_mail_outlined,
                        color: AppColors.primary, size: 22),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Entrer en contact',
                              style: AppTypography.titleLg),
                          Text(
                            _proprioNom != null
                                ? 'Votre message sera envoyé à $_proprioNom'
                                : 'Propriétaire de l\'annonce',
                            style: AppTypography.labelSm
                                .copyWith(color: AppColors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Fermer',
                      onPressed:
                          _loading ? null : () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const Divider(height: AppSpacing.lg),
                Text(
                  'En envoyant ce message, vous acceptez de transmettre les '
                  'informations suivantes — nom complet, âge, numéro de '
                  'téléphone et adresse e-mail — au propriétaire du bien afin '
                  'qu\'il puisse vous répondre.',
                  style: AppTypography.bodyMd,
                ),
                const SizedBox(height: AppSpacing.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: AppRadius.borderMd,
                    border: Border.all(color: AppColors.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InfoRow(
                          icon: Icons.person_outline,
                          label: 'Nom complet',
                          value: p.fullName ?? '—'),
                      _InfoRow(
                          icon: Icons.cake_outlined,
                          label: 'Âge',
                          value: p.calculatedAge != null
                              ? '${p.calculatedAge} ans'
                              : '—'),
                      _InfoRow(
                          icon: Icons.phone_outlined,
                          label: 'Téléphone',
                          value: p.phone ?? '—'),
                      _InfoRow(
                          icon: Icons.email_outlined,
                          label: 'E-mail',
                          value: p.email),
                      const Divider(height: AppSpacing.lg),
                      if (widget.chambreName != null)
                        _InfoRow(
                            icon: Icons.bed_outlined,
                            label: 'Chambre',
                            value: widget.chambreName!),
                      _InfoRow(
                          icon: Icons.apartment_outlined,
                          label: 'Immeuble',
                          value: widget.immeubleName),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                CandidatureDossierSection(
                  locataireId: p.id,
                  onChanged: _onCandidature,
                  loadTypes: widget.loadTypes,
                  loadDocs: widget.loadDocs,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: _msgCtrl,
                  enabled: !_loading,
                  minLines: 3,
                  maxLines: 6,
                  textInputAction: TextInputAction.newline,
                  // Un message vide créerait une demande fantôme (sans aucun
                  // message) : on garde le bouton actif seulement s'il y a du
                  // texte → rebuild à chaque frappe.
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Votre message',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText:
                        'Bonjour, je suis intéressé(e) par cette annonce…',
                    // Dit pourquoi « Envoyer » est grisé tant qu'il est vide.
                    helperText: _msgCtrl.text.trim().isEmpty
                        ? 'Écrivez un message pour activer « Envoyer ».'
                        : null,
                    helperMaxLines: 2,
                    border:
                        OutlineInputBorder(borderRadius: AppRadius.borderMd),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      key: const ValueKey('contact-error'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.errorContainer,
                        borderRadius: AppRadius.borderMd,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline,
                              size: 18, color: AppColors.onErrorContainer),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              '$_error Votre message est conservé : '
                              'vous pouvez réessayer.',
                              style: AppTypography.bodyMd.copyWith(
                                  color: AppColors.onErrorContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppButton.cancel(
                      size: AppButtonSize.compact,
                      label: 'Annuler',
                      onPressed:
                          _loading ? null : () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    AppButton.primary(
                      size: AppButtonSize.compact,
                      icon: Icons.send_outlined,
                      label: _candidature.enabled ? 'Envoyer ma candidature' : 'Envoyer',
                      isBusy: _loading,
                      onPressed: (_loading || _msgCtrl.text.trim().isEmpty)
                          ? null
                          : _envoyer,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          Text('$label : ',
              style: AppTypography.labelMd
                  .copyWith(color: AppColors.onSurfaceVariant)),
          Expanded(child: Text(value, style: AppTypography.bodyMd)),
        ],
      ),
    );
  }
}
