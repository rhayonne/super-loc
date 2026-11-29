import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/etat_de_lieux.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:habitafrance/utils/user_message.dart';

// Dialogue « Inviter un locataire » (nom, e-mail, téléphone) → crée le compte via
// la fonction edge `invite-locataire` et envoie l'e-mail d'activation.
//
// Extrait de `etat_de_lieux_page.dart` (audit M23) pour que le même dialogue
// serve **aussi hors de l'EDL** (raccourci « Inviter un locataire » de la
// Vue générale) sans dupliquer la validation (e-mail/téléphone déjà pris…).

/// Nom proposé dans « Enregistrer un nouveau locataire » à partir de ce qui a
/// été tapé dans la recherche : vide si la saisie ressemble à un e-mail (« @ »)
/// ou ne contient aucune lettre ; sinon espaces réduits et initiale de chaque
/// mot en majuscule (aussi après « - » et « ' »). Le reste n'est pas touché.
@visibleForTesting
String prepareLocataireName(String? typed) {
  final t = (typed ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t.isEmpty ||
      t.contains('@') ||
      !RegExp(r'\p{L}', unicode: true).hasMatch(t)) {
    return '';
  }
  final out = StringBuffer();
  var startOfWord = true;
  for (final ch in t.runes.map(String.fromCharCode)) {
    out.write(startOfWord ? ch.toUpperCase() : ch);
    startOfWord = ch == ' ' || ch == '-' || ch == "'" || ch == '’';
  }
  return out.toString();
}

/// Résultat du dialogue de création : le locataire + l'e-mail d'invitation
/// est-il réellement parti ?
typedef CreerLocataireResult = ({UsersClient user, bool emailSent});

/// Message affiché après « Créer et inviter » : succès si l'e-mail est parti,
/// sinon avertissement (le compte existe, mais personne n'a été prévenu).
@visibleForTesting
({String message, bool isWarning}) invitationFeedback({
  required String email,
  required bool emailSent,
}) => emailSent
    ? (message: 'Invitation envoyée à $email.', isWarning: false)
    : (
        message:
            'Compte créé mais l\'e-mail n\'a pas pu être envoyé : utilisez '
            '« Renvoyer » dans Locataires invités.',
        isWarning: true,
      );

/// Date d'entrée annoncée dans l'e-mail d'invitation : début du bail s'il est
/// déjà connu, sinon date de l'EDL d'entrée ; rien pour une sortie.
DateTime? invitationDateEntree({
  required String typeEdl,
  required DateTime edlDate,
  DateTime? dateDebutBail,
}) => typeEdl == 'entree' ? (dateDebutBail ?? edlDate) : null;

/// Snackbar PERSISTANT (croix, ~10 s) de fin de création : remplace les
/// messages en file (un snackbar « Enregistré » encore affiché retardait le
/// nôtre de 4 s) et reste lisible assez longtemps pour un avertissement.
void showInvitationSnack(
  BuildContext context,
  CreerLocataireResult r, {
  bool clearQueue = true,
}) {
  final f = invitationFeedback(email: r.user.email, emailSent: r.emailSent);
  final messenger = ScaffoldMessenger.of(context);
  if (clearQueue) messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        f.message,
        style: f.isWarning ? TextStyle(color: AppColors.onError) : null,
      ),
      backgroundColor: f.isWarning ? AppColors.error : null,
      duration: Duration(seconds: f.isWarning ? 15 : 10),
      showCloseIcon: true,
      closeIconColor: f.isWarning ? AppColors.onError : null,
    ),
  );
}

/// Raccourci **hors EDL** : ouvre le dialogue de création/invitation d'un
/// locataire (aucun bien précisé) puis affiche le retour d'invitation. Utilisé
/// par la Vue générale du propriétaire (audit M23) — l'invitation n'est plus
/// cachée au fond du formulaire d'un état des lieux.
Future<void> showInviterLocataireDialog(BuildContext context) async {
  final uid = AuthService.currentUser?.id;
  if (uid == null) return;
  final res = await showDialog<CreerLocataireResult>(
    context: context,
    builder: (_) => CreerLocataireDialog(proprietaireId: uid),
  );
  if (res == null || !context.mounted) return;
  showInvitationSnack(context, res);
}

class CreerLocataireDialog extends StatefulWidget {
  final String proprietaireId;

  /// Texte tapé dans la recherche (prérempli dans « Nom complet » s'il n'est
  /// pas un e-mail — voir [prepareLocataireName]).
  final String? initialName;

  /// Contexte transmis à l'e-mail d'invitation (le logement concerné).
  final String? immeubleNom;
  final String? chambreNom;
  final DateTime? dateEntree;

  /// Remplace la vérification d'e-mail existant (tests : pas de réseau).
  @visibleForTesting
  final Future<bool> Function(String email)? emailExistsCheck;

  const CreerLocataireDialog({
    super.key,
    required this.proprietaireId,
    this.initialName,
    this.immeubleNom,
    this.chambreNom,
    this.dateEntree,
    this.emailExistsCheck,
  });

  @override
  State<CreerLocataireDialog> createState() => CreerLocataireDialogState();
}

class CreerLocataireDialogState extends State<CreerLocataireDialog> {
  final _formKey = GlobalKey<FormBuilderState>();
  late final _nameCtrl = TextEditingController(
    text: prepareLocataireName(widget.initialName),
  );
  final _emailCtrl = TextEditingController();

  bool _isSaving = false;
  String? _emailError;
  String? _phoneError;
  String? _error;

  @override
  void initState() {
    super.initState();
    // L'erreur « e-mail déjà enregistré » ne doit pas survivre à une
    // modification du champ : elle décrivait l'ancienne valeur.
    _emailCtrl.addListener(_clearEmailError);
  }

  void _clearEmailError() {
    if (_emailError != null) setState(() => _emailError = null);
  }

  @override
  void dispose() {
    _emailCtrl.removeListener(_clearEmailError);
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    _formKey.currentState?.save();
    final phone = (_formKey.currentState?.value['telephone'] as String? ?? '')
        .trim();

    if (name.isEmpty || email.isEmpty) {
      setState(() => _error = 'Le nom et l\'e-mail sont obligatoires.');
      return;
    }

    setState(() {
      _isSaving = true;
      _emailError = null;
      _phoneError = null;
      _error = null;
    });

    try {
      if (await (widget.emailExistsCheck ?? EtatDesLieuxDatasource.emailExists)(
        email,
      )) {
        setState(() {
          _emailError =
              'Cet e-mail est déjà enregistré. Recherchez ce locataire par son '
              'e-mail complet dans le champ de recherche.';
          _isSaving = false;
        });
        return;
      }

      if (phone.isNotEmpty && await EtatDesLieuxDatasource.phoneExists(phone)) {
        setState(() {
          _phoneError = 'Ce numéro de téléphone est déjà enregistré.';
          _isSaving = false;
        });
        return;
      }

      final invited = await EtatDesLieuxDatasource.inviteLocataireWithStatus(
        fullName: name,
        email: email,
        proprietaireId: widget.proprietaireId,
        phone: phone.isEmpty ? null : phone,
        immeubleNom: widget.immeubleNom,
        chambreNom: widget.chambreNom,
        dateEntree: widget.dateEntree,
      );

      if (mounted) {
        Navigator.of(context).pop<CreerLocataireResult>((
          user: UsersClient(
            id: invited.userId,
            createdAt: DateTime.now(),
            email: email,
            fullName: name,
            phone: phone.isEmpty ? null : phone,
          ),
          emailSent: invited.emailSent,
        ));
      }
    } catch (e) {
      final msg = e.toString();
      if (mounted) {
        if (msg.contains('déjà enregistré') ||
            msg.contains('already been registered') ||
            msg.contains('already registered')) {
          setState(() {
            _emailError = 'Un compte avec cet e-mail existe déjà.';
            _isSaving = false;
          });
        } else {
          setState(() {
            _error = userMessage(e);
            _isSaving = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Inviter un locataire'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: FormBuilder(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  controller: _nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nom complet *',
                    hintText: 'Jean Dupont',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'E-mail *',
                    hintText: 'jean@example.com',
                    errorText: _emailError,
                    // Le message d'e-mail déjà pris est long : il passe à la
                    // ligne au lieu d'être tronqué par « … ».
                    errorMaxLines: 4,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                PhoneField(name: 'telephone', labelText: 'Téléphone'),
                if (_phoneError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _phoneError!,
                    style: AppTypography.bodyMd.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _error!,
                    style: AppTypography.bodyMd.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          style: AppTheme.cancelButtonStyle,
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onPrimary,
                  ),
                )
              : const Text('Créer et inviter'),
        ),
      ],
    );
  }
}

