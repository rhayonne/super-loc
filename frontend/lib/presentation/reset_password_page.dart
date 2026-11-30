import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Page « Choisir un nouveau mot de passe », ouverte quand l'app reçoit un lien
/// de récupération (`AuthChangeEvent.passwordRecovery`, voir `my_app.dart`).
///
/// La règle (8 caractères minimum) est affichée **avant** la saisie. Si la
/// session de récupération est absente ou périmée (lien expiré, déjà utilisé),
/// la page l'annonce et renvoie vers « Mot de passe oublié ».
/// Conseil ajouté aux écrans « lien expiré » : le lien de récupération est lié
/// au navigateur ET à l'adresse (origine) d'où la demande a été faite — un
/// lien demandé depuis `localhost` n'aboutit pas depuis `127.0.0.1`.
const String _kRedemanderLien =
    'Redemandez un lien depuis le même navigateur et la même adresse.';

/// Conseil de rapidité du lien de réinitialisation. Volontairement **sans
/// durée chiffrée** : la fenêtre PKCE de GoTrue (`flow_state`) est réglable
/// selon l'environnement (5 min par défaut) et on ne doit pas promettre un
/// nombre faux.
const String _kOuvrirVite =
    'Ouvrez le lien rapidement (dans les minutes qui suivent), dans le même '
    'navigateur que celui où vous avez fait la demande.';

/// Texte de l'écran « lien expiré ». [invitation] : `true` = lien d'une
/// invitation (compte à activer), `false` = réinitialisation de mot de passe,
/// `null` = on ne sait pas (cas actuel de la route `/reset-password`, GoTrue ne
/// distingue pas les deux dans l'URL d'erreur) → texte neutre qui couvre les deux.
@visibleForTesting
String expiredLinkText({bool? invitation, bool firstPassword = false}) {
  // Lien de CONFIRMATION d'inscription (nouveau backend) : la session limitée
  // de 30 min a vieilli, ou le lien a déjà servi. « Mot de passe oublié » est
  // la sortie : sur un compte sans mot de passe il confirme l'e-mail ET
  // permet de le choisir.
  if (firstPassword) {
    return 'Ce lien de confirmation a expiré ou a déjà été utilisé.\n\n'
        'Pas de panique : utilisez « Mot de passe oublié » avec votre adresse '
        'e-mail, vous recevrez un nouveau lien pour choisir votre mot de '
        'passe. Ouvrez-le rapidement, il est à usage unique.';
  }
  switch (invitation) {
    case true:
      return 'Votre invitation a expiré : demandez à la personne qui vous a '
          'invité de la renvoyer.\n\n'
          'Le lien est à usage unique : il ne fonctionne plus une fois ouvert.';
    case false:
      return 'Ce lien de réinitialisation a expiré ou a déjà été utilisé, ou il '
          'n\'a pas été ouvert dans le bon navigateur.\n\n'
          '$_kOuvrirVite Sinon, demandez un nouveau lien.\n\n'
          '$_kRedemanderLien';
    case null:
      return 'Ce lien a expiré ou a déjà été utilisé, ou il n\'a pas été '
          'ouvert dans le bon navigateur.\n\n'
          '$_kOuvrirVite Sinon, demandez un nouveau lien.\n\n'
          '$_kRedemanderLien\n\n'
          'Si c\'était une invitation, demandez à la personne qui vous a '
          'invité de la renvoyer.';
  }
}

class ResetPasswordPage extends StatefulWidget {
  /// Force l'état « lien expiré » (erreur renvoyée dans l'URL par GoTrue).
  final bool expired;

  /// Nature du lien expiré (voir [expiredLinkText]) : `null` = inconnue.
  final bool? invitation;

  /// Mode « premier mot de passe » : l'e-mail vient d'être confirmé (lien de
  /// confirmation d'inscription, session limitée) et la personne choisit le
  /// mot de passe de son nouveau compte — pas un « nouveau » mot de passe.
  final bool firstPassword;

  /// Session de récupération présente ? Injectable pour les tests.
  final bool Function()? hasSession;

  /// Application du mot de passe — injectable pour les tests.
  final Future<PasswordResult> Function(String password)? updater;

  /// Appelé après succès (défaut : aller à `/profile`).
  final VoidCallback? onDone;

  /// Appelé par « Mot de passe oublié » depuis l'état expiré (défaut : ouvre
  /// le pop-up de connexion sur la vue « Mot de passe oublié »).
  final VoidCallback? onRequestNewLink;

  /// Appelé par « Retour à l'accueil » depuis l'état expiré (défaut : route `/`).
  final VoidCallback? onGoHome;

  const ResetPasswordPage({
    super.key,
    this.expired = false,
    this.invitation,
    this.firstPassword = false,
    this.hasSession,
    this.updater,
    this.onDone,
    this.onRequestNewLink,
    this.onGoHome,
  });

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _busy = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  bool _done = false;
  String? _error;
  late bool _expired;

  @override
  void initState() {
    super.initState();
    final has =
        (widget.hasSession ??
            (widget.firstPassword
                ? () => AuthService.pgFlow.hasPendingSetup
                : () => PasswordService.hasSession))();
    _expired = widget.expired || !has;
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final password = _formKey.currentState!.value['password'] as String;
    setState(() {
      _busy = true;
      _error = null;
    });
    final update =
        widget.updater ??
        (widget.firstPassword
            ? AuthService.pgFlow.completeFirstPassword
            : (String p) => PasswordService.updatePassword(p));
    PasswordResult result;
    try {
      result = await update(password);
    } catch (_) {
      result = const PasswordResult.failure(
        'Impossible de modifier le mot de passe. Réessayez.',
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _done = true;
      } else if (result.sessionExpired) {
        _expired = true;
      } else {
        _error = result.message;
      }
    });
  }

  void _goOn() {
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).pushNamedAndRemoveUntil('/profile', (r) => false);
    }
  }

  void _requestNewLink() {
    if (widget.onRequestNewLink != null) {
      widget.onRequestNewLink!();
      return;
    }
    // Le pop-up s'ouvre sur « Mot de passe oublié », par-dessus cette page
    // (« Aller à l'accueil » y ramène).
    showConnexionDialog(context, startWithForgotPassword: true);
  }

  void _goHome() {
    if (widget.onGoHome != null) {
      widget.onGoHome!();
      return;
    }
    Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLowest,
                  borderRadius: AppRadius.borderXl,
                  border: Border.all(color: AppColors.outlineVariant),
                ),
                child: _done
                    ? _buildDone()
                    : _expired
                        ? _buildExpired()
                        : _buildForm(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: AppTypography.titleLg.copyWith(color: AppColors.primary),
      );

  Widget _buildExpired() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.link_off, size: 40, color: AppColors.error),
        const SizedBox(height: AppSpacing.md),
        _title('Lien expiré ou déjà utilisé'),
        const SizedBox(height: AppSpacing.sm),
        Text(
          expiredLinkText(
            invitation: widget.invitation,
            firstPassword: widget.firstPassword,
          ),
          textAlign: TextAlign.center,
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppButton.primary(
          label: 'Mot de passe oublié',
          icon: Icons.lock_reset,
          fullWidth: true,
          onPressed: _requestNewLink,
        ),
        const SizedBox(height: AppSpacing.sm),
        // Sans ce lien, l'écran était une impasse (aucun retour vers le site).
        AppButton.cancel(
          label: 'Retour à l\'accueil',
          icon: Icons.home_outlined,
          fullWidth: true,
          onPressed: _goHome,
        ),
      ],
    );
  }

  Widget _buildDone() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.check_circle_outline, size: 40, color: AppColors.success),
        const SizedBox(height: AppSpacing.md),
        _title(
          widget.firstPassword ? 'Votre compte est prêt' : 'Mot de passe modifié',
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          widget.firstPassword
              ? 'Votre mot de passe est enregistré. Vous êtes connecté(e).'
              : 'Votre nouveau mot de passe est enregistré. Vous êtes connecté(e).',
          textAlign: TextAlign.center,
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppButton.primary(
          label: 'Continuer',
          icon: Icons.arrow_forward,
          fullWidth: true,
          onPressed: _goOn,
        ),
      ],
    );
  }

  Widget _buildForm() {
    return FormBuilder(
      key: _formKey,
      // Validation « à la volée » : l'erreur (« au moins 8 caractères »…)
      // disparaît dès que la saisie devient valide, au lieu de rester périmée.
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: () {
        if (_error != null) setState(() => _error = null);
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(
            widget.firstPassword
                ? 'Choisir mon mot de passe'
                : 'Choisir un nouveau mot de passe',
          ),
          const SizedBox(height: AppSpacing.sm),
          if (widget.firstPassword) ...[
            Text(
              'Votre adresse e-mail est confirmée. Choisissez maintenant le '
              'mot de passe de votre compte.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMd.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          // La règle est annoncée AVANT la saisie.
          Text(
            PasswordRules.hint,
            textAlign: TextAlign.center,
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          FormBuilderTextField(
            name: 'password',
            obscureText: _obscure,
            enabled: !_busy,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            // La confirmation dépend de ce champ : on la revalide aussi, sinon
            // « Les deux mots de passe ne correspondent pas » resterait affiché.
            onChanged: (_) {
              final f = _formKey.currentState?.fields['confirm'];
              if (f != null && (f.value as String? ?? '').isNotEmpty) {
                f.validate();
              }
            },
            decoration: InputDecoration(
              labelText: widget.firstPassword
                  ? 'Mot de passe'
                  : 'Nouveau mot de passe',
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Afficher' : 'Masquer',
                icon: Icon(
                  _obscure ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            validator: PasswordRules.validateNew,
          ),
          const SizedBox(height: AppSpacing.md),
          FormBuilderTextField(
            name: 'confirm',
            obscureText: _obscureConfirm,
            enabled: !_busy,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Confirmer le mot de passe',
              suffixIcon: IconButton(
                tooltip: _obscureConfirm ? 'Afficher' : 'Masquer',
                icon: Icon(
                  _obscureConfirm ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
            validator: (v) => PasswordRules.validateConfirmation(
              v,
              _formKey.currentState?.fields['password']?.value as String?,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.08),
                borderRadius: AppRadius.borderMd,
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 18, color: AppColors.error),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _error!,
                      style: AppTypography.bodyMd.copyWith(
                        color: AppColors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          AppButton.primary(
            label: 'Enregistrer le mot de passe',
            icon: Icons.lock_outline,
            fullWidth: true,
            isBusy: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
