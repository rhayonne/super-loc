import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/presentation/users/signup_messages.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/utils/email_field.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:habitafrance/utils/responsive_form_wrapper.dart';

class CrierCompteProprietairePage extends StatefulWidget {
  /// Voir `CrierCompteLocatairePage.askPassword`.
  final bool? askPassword;

  const CrierCompteProprietairePage({super.key, this.askPassword});

  @override
  State<CrierCompteProprietairePage> createState() =>
      _CrierCompteProprietairePageState();
}

class _CrierCompteProprietairePageState
    extends State<CrierCompteProprietairePage> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _isLoading = false;
  bool _obscurePwd = true;
  bool _obscureConfirm = true;

  bool get _askPassword => widget.askPassword ?? !EnvConfig.usesOwnBackend;

  /// Une erreur déjà affichée est ré-évaluée à chaque frappe : elle disparaît
  /// dès que la valeur devient correcte (sinon elle restait rouge jusqu'au
  /// prochain envoi, même champ rempli). Aucune erreur → rien : on ne crie
  /// pas pendant la première saisie.
  void _revalidateIfError(List<String> names) {
    for (final n in names) {
      final f = _formKey.currentState?.fields[n];
      if (f != null && f.hasError) f.validate();
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final values = _formKey.currentState!.value;

    setState(() => _isLoading = true);
    try {
      final fullName = (values['full_name'] as String).trim();
      final email = (values['email'] as String).trim();
      final phone = values['phone'] as String?;
      final note = (values['note'] as String?)?.trim();
      final password = _askPassword ? values['password'] as String : null;

      await AuthService.signUp(
        email: email,
        password: password,
        type: UserType.proprietaire,
        fullName: fullName,
        phone: phone,
        note: note,
      );

      // Notificação ao admin — best-effort, não bloqueia.
      // Supabase: logo agora (a conta já existe). Novo backend: o perfil só
      // nasce na confirmação do e-mail, então `notify-proprietaire` responderia
      // `no_recent_signup` — a chamada é feita depois do `password/set`
      // (AuthService.pgFlow.afterFirstPassword), com a [note] guardada.
      if (_askPassword) {
        AuthService.notifyProprietaireRegistration(email: email, note: note);
      }

      if (!mounted) return;
      _showSuccessDialog();
    } catch (e) {
      _showError(authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showSuccessDialog() {
    final own = !_askPassword;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text(own ? 'Vérifiez vos e-mails' : 'Demande enregistrée'),
        content: Text(
          signupSuccessContent(ownBackend: own, proprietaire: true),
        ),
        actions: [
          AppButton.primary(
            label: own ? "Retour à l'accueil" : 'Se connecter',
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pushReplacementNamed('/');
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Inscription Propriétaire'),
          leading: const BackButton(),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ResponsiveFormWrapper(
              maxWidth: 500,
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLowest,
                  borderRadius: AppRadius.borderXl,
                  border: Border.all(color: AppColors.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadowTint.withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: FormBuilder(
                  key: _formKey,
                  child: AutofillGroup(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Créez votre compte',
                        style: AppTypography.headlineMd,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Remplissez le formulaire ci-dessous. Votre demande '
                        'est transmise à un administrateur de la plateforme, '
                        'qui activera votre compte. Vous recevrez alors un '
                        'e-mail avec les détails de l\'activation et le lien '
                        'pour accéder à votre espace.'
                        '${_askPassword ? '' : ' Vous choisirez votre mot de '
                              'passe après avoir confirmé votre adresse '
                              'e-mail.'}',
                        style: AppTypography.bodyMd.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      FormBuilderTextField(
                        name: 'full_name',
                        autofillHints: const [AutofillHints.name],
                        onChanged: (_) => _revalidateIfError(const ['full_name']),
                        decoration: const InputDecoration(
                          labelText: 'Nom complet',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'Jean Dupont',
                        ),
                        textCapitalization: TextCapitalization.words,
                        validator: FormBuilderValidators.required(
                          errorText: 'Champ obligatoire',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      EmailField(
                        name: 'email',
                        required: true,
                        autofillHints: const [AutofillHints.email],
                      ),
                      const SizedBox(height: AppSpacing.md),

                      PhoneField(name: 'phone', labelText: 'Téléphone (facultatif)'),
                      const SizedBox(height: AppSpacing.md),

                      if (_askPassword) ...[
                      FormBuilderTextField(
                        name: 'password',
                        autofillHints: const [AutofillHints.newPassword],
                        onChanged: (_) => _revalidateIfError(const ['password', 'password_confirm']),
                        obscureText: _obscurePwd,
                        decoration: InputDecoration(
                          labelText: 'Mot de passe',
 floatingLabelBehavior: FloatingLabelBehavior.always,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePwd
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            tooltip: _obscurePwd
                                ? 'Afficher le mot de passe'
                                : 'Masquer le mot de passe',
                            onPressed: () =>
                                setState(() => _obscurePwd = !_obscurePwd),
                          ),
                        ),
                        validator: FormBuilderValidators.compose([
                          FormBuilderValidators.required(errorText: 'Champ obligatoire'),
                          FormBuilderValidators.minLength(
                            6,
                            errorText: '6 caractères minimum',
                          ),
                        ]),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      FormBuilderTextField(
                        name: 'password_confirm',
                        autofillHints: const [AutofillHints.newPassword],
                        onChanged: (_) => _revalidateIfError(const ['password_confirm']),
                        obscureText: _obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirmer le mot de passe',
 floatingLabelBehavior: FloatingLabelBehavior.always,
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            tooltip: _obscureConfirm
                                ? 'Afficher le mot de passe'
                                : 'Masquer le mot de passe',
                            onPressed: () => setState(
                              () => _obscureConfirm = !_obscureConfirm,
                            ),
                          ),
                        ),
                        validator: (val) {
                          final pwd =
                              _formKey.currentState?.fields['password']?.value
                                  as String?;
                          if (val == null || val.isEmpty) {
                            return 'Champ obligatoire';
                          }
                          if (val != pwd) {
                            return 'Les mots de passe ne correspondent pas';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      ],
                      FormBuilderTextField(
                        name: 'note',
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Message (facultatif)',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText:
                              'Présentez-vous ou ajoutez une note pour l\'administrateur…',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      AppButton.primary(
                        label: 'Envoyer ma demande',
                        isBusy: _isLoading,
                        fullWidth: true,
                        onPressed: _isLoading ? null : _submit,
                      ),
                    ],
                  )),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

}
