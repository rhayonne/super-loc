import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/demandes_contact.dart';
import 'package:habitafrance/data/models/profile_card_data.dart';
import 'package:habitafrance/data/models/profile_visibility.dart';
import 'package:habitafrance/data/models/candidature.dart';
import 'package:habitafrance/presentation/widgets/candidature_dialog.dart';
import 'package:habitafrance/data/models/document_locataire.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/utils/user_message.dart';
import 'package:habitafrance/presentation/widgets/action_snack.dart';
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
///
/// [onOuvrirDiscussion] : quand la fiche vit dans le **quadro** du locataire,
/// le snackbar de succès propose « Ouvrir la discussion » (ouvre le fil dans
/// le quadro). Sans quadro (accueil public), seul le message est affiché.
///
/// Le [profile] reçu est **rechargé** avant d'ouvrir le pop-up (best-effort) :
/// la liste des données transmises doit refléter les réglages de « Ma fiche de
/// profil » **du moment**, pas ceux d'une fiche chargée il y a longtemps.
Future<void> showContactDialog(
  BuildContext context, {
  required UsersClient profile,
  required int immeubleId,
  required String immeubleName,
  int? chambreId,
  String? chambreName,
  VoidCallback? onSent,
  ValueChanged<int>? onOuvrirDiscussion,
  Future<UsersClient?> Function()? reloadProfile,
  @visibleForTesting
  Future<void> Function(String message, List<int> documentIds)? sendOverride,
  @visibleForTesting
  Future<int?> Function()? findDemandeIdOverride,
}) async {
  // Le messager est capturé AVANT tout `await` : `onSent` fait souvent
  // recharger la fiche hôte (qui démonte le widget appelant), et le message de
  // succès ne doit pas dépendre de ce `context` encore monté.
  final messenger = ScaffoldMessenger.maybeOf(context);
  var fresh = profile;
  try {
    fresh = await (reloadProfile ?? AuthService.loadCurrentProfile)() ?? profile;
  } catch (_) {/* best-effort : on garde la fiche reçue */}
  if (!context.mounted) return;
  final outcome = await showDialog<ContactOutcome>(
    context: context,
    builder: (ctx) => ContactDialog(
      profile: fresh,
      immeubleId: immeubleId,
      immeubleName: immeubleName,
      chambreName: chambreName,
      // L'envoi vit DANS le dialogue : il reste ouvert tant que ça n'a pas
      // réussi, pour que le texte et la sélection de documents ne se perdent
      // jamais sur un échec réseau (B2).
      send: sendOverride ??
          (message, documentIds) =>
              DemandesContactDatasource.createWithMessage(
                locataireId: fresh.id,
                immeubleId: immeubleId,
                chambreId: chambreId,
                message: message,
                documentIds: documentIds,
              ),
    ),
  );
  if (outcome == null) return; // annulé : rien n'est parti
  onSent?.call();
  final texte = switch (outcome) {
    ContactOutcome.sent => 'Votre message a été envoyé au propriétaire.',
    ContactOutcome.sentCandidature =>
      'Candidature envoyée, sans document partagé.',
    ContactOutcome.sentWithDocuments =>
      'Candidature envoyée, avec les documents choisis.',
    // Le message est parti, aucun document n'est partagé (sans risque).
    ContactOutcome.sentWithoutShare => "Message envoyé, mais votre dossier n'a "
        "pas pu être partagé. Aucun document n'a été transmis.",
  };
  // Retrouve le fil créé (best-effort) pour proposer de l'ouvrir : sans quadro
  // ([onOuvrirDiscussion] nul) ou sans id, on se contente du message.
  int? demandeId;
  if (onOuvrirDiscussion != null) {
    try {
      demandeId = await (findDemandeIdOverride ??
          () => DemandesContactDatasource.existingDemandeId(
                locataireId: fresh.id,
                chambreId: chambreId,
                immeubleId: immeubleId,
              ))();
    } catch (_) {/* best-effort : pas d'action, juste le message */}
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(contactSentSnackBar(
      texte,
      onOpen: demandeId == null
          ? null
          : () => onOuvrirDiscussion!(demandeId!),
    ));
}

/// Snackbar de succès d'un envoi de contact/candidature. Avec [onOpen], porte
/// l'action « Ouvrir la discussion ». Durée explicite (≥ 10 s avec action,
/// pour avoir le temps de cliquer ; voir [snackDuration]).
@visibleForTesting
SnackBar contactSentSnackBar(String texte, {VoidCallback? onOpen}) => SnackBar(
      content: Text(texte),
      duration: snackDuration(hasAction: onOpen != null, base: const Duration(seconds: 6)),
      persist: false,
      action: onOpen == null
          ? null
          : SnackBarAction(label: 'Ouvrir la discussion', onPressed: onOpen),
    );

/// Issue d'un envoi réussi, renvoyée par [ContactDialog] à `showContactDialog`.
enum ContactOutcome {
  /// Simple message (pas de candidature).
  sent,

  /// Candidature envoyée **sans** document partagé (interrupteur allumé, rien coché).
  sentCandidature,

  /// Candidature envoyée avec au moins un document.
  sentWithDocuments,

  /// Message parti, mais le partage du dossier a échoué.
  sentWithoutShare,
}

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

  /// Dernier texte pré-rempli par la candidature (le texte automatique).
  String? _prefill;

  /// Le locataire a tapé dans le champ : son texte n'est **jamais** écrasé ni
  /// retiré par la candidature (voir [_onCandidature]).
  bool _userEdited = false;

  void _onCandidature(CandidatureSelection sel) {
    final msg = candidatureMessage(
        chambreName: widget.chambreName,
        immeubleName: widget.immeubleName,
        selectedCount: sel.documentIds.length);
    setState(() {
      final vide = _msgCtrl.text.trim().isEmpty;
      if (sel.enabled && (vide || !_userEdited)) {
        // Texte absent ou encore automatique : on le (re)génère, le nombre de
        // documents choisis change la phrase.
        _msgCtrl.text = msg;
        _prefill = msg;
        _userEdited = false;
      } else if (!sel.enabled && _prefill != null && !_userEdited) {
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
      Navigator.of(context).pop(ids.isNotEmpty
          ? ContactOutcome.sentWithDocuments
          : _candidature.enabled
              ? ContactOutcome.sentCandidature
              : ContactOutcome.sent);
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
          // Contenu défilable + actions FIXES en bas : sur petit écran (ou avec
          // le clavier) « Envoyer » reste visible sans avoir à faire défiler.
          // (Indentation du bloc défilable volontairement inchangée : diff minimal.)
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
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
                Builder(builder: (context) {
                  // Seulement ce que la personne accepte de montrer (réglages
                  // de « Ma fiche de profil ») : un champ masqué n'est pas listé.
                  final d = contactDisclosure(p);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.consentSentence,
                        key: const ValueKey('contact-consent'),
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
                                value: d.fullName ?? '—'),
                            for (final e in d.fields.entries)
                              _InfoRow(
                                  icon: _iconOf(e.key),
                                  label: e.key.label,
                                  value: e.value),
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
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Autre chose à montrer, ou à cacher ? Réglez-le dans '
                        '« Mon Profil › Ma fiche de profil ».',
                        style: AppTypography.labelSm
                            .copyWith(color: AppColors.onSurfaceVariant),
                      ),
                    ],
                  );
                }),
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
                  onChanged: (v) => setState(() {
                    // Seule une frappe fait passer le texte « à lui » (le
                    // texte automatique est posé par le contrôleur, sans passer
                    // ici).
                    _userEdited = v != _prefill;
                  }),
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
              ],
            ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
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
    );
  }
}

IconData _iconOf(ProfileVisibilityField f) => switch (f) {
      ProfileVisibilityField.age => Icons.cake_outlined,
      ProfileVisibilityField.phone => Icons.phone_outlined,
      ProfileVisibilityField.email => Icons.email_outlined,
    };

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
