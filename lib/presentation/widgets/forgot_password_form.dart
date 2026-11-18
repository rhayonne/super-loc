import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/email_field.dart';
import 'package:material_ui/material_ui.dart';

/// Envoie un e-mail de réinitialisation : « Mot de passe oublié ? ».
///
/// Affiché **dans** la carte de connexion ([LoginCard]) à la place du
/// formulaire. Le message de confirmation est volontairement **identique** que
/// le compte existe ou non ([PasswordService.neutralResetMessage]) : on ne
/// révèle jamais si une adresse a un compte.
class ForgotPasswordForm extends StatefulWidget {
  /// Adresse déjà saisie dans le formulaire de connexion (peut être vide).
  final String? initialEmail;

  /// Retour au formulaire de connexion.
  final VoidCallback onBack;

  /// Envoi — injectable pour les tests. Défaut : [PasswordService.sendResetEmail].
  final Future<PasswordResult> Function(String email)? sender;

  const ForgotPasswordForm({
    super.key,
    required this.onBack,
    this.initialEmail,
    this.sender,
  });

  @override
  State<ForgotPasswordForm> createState() => _ForgotPasswordFormState();
}

class _ForgotPasswordFormState extends State<ForgotPasswordForm> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _busy = false;
  String? _error;
  String? _confirmation;

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final email = (_formKey.currentState!.value['email'] as String).trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    final send = widget.sender ?? PasswordService.sendResetEmail;
    final result = await send(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _confirmation = result.message;
      } else {
        _error = result.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sent = _confirmation != null;
    return FormBuilder(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mot de passe oublié',
            textAlign: TextAlign.center,
            style: AppTypography.titleLg.copyWith(color: AppColors.primary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Saisissez l\'adresse e-mail de votre compte : nous vous envoyons '
            'un lien pour choisir un nouveau mot de passe.',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (sent)
            _Banner(
              message: _confirmation!,
              color: AppColors.success,
              icon: Icons.mark_email_read_outlined,
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                'E-MAIL',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            EmailField(
              name: 'email',
              labelText: null,
              required: true,
              hintText: 'nom@exemple.fr',
              initialValue: widget.initialEmail,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.done,
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.lg),
              _Banner(
                message: _error!,
                color: AppColors.error,
                icon: Icons.error_outline,
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            AppButton.primary(
              label: 'Envoyer le lien',
              icon: Icons.send_outlined,
              fullWidth: true,
              isBusy: _busy,
              onPressed: _submit,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextButton(
            onPressed: _busy ? null : widget.onBack,
            child: const Text('Retour à la connexion'),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final String message;
  final Color color;
  final IconData icon;
  const _Banner({
    required this.message,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodyMd.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
