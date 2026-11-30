import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/presentation/users/signup_messages.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/utils/email_field.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/presentation/login_dialog.dart' show resumeContactIntent;
import 'package:habitafrance/presentation/widgets/app_button.dart';

class CrierCompteLocatairePage extends StatefulWidget {
  /// Demande-t-on un mot de passe à l'inscription ? `null` = selon la cible :
  /// **oui** sur Supabase (GoTrue l'exige), **non** sur le nouveau backend, où
  /// le mot de passe n'est choisi qu'**après** la confirmation de l'e-mail
  /// (E4c). Injectable pour les tests.
  final bool? askPassword;

  const CrierCompteLocatairePage({super.key, this.askPassword});

  @override
  State<CrierCompteLocatairePage> createState() =>
      _CrierCompteLocatairePageState();
}

class _CrierCompteLocatairePageState extends State<CrierCompteLocatairePage> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _isLoading = false;
  bool _obscurePwd = true;
  bool _obscureConfirm = true;
  int? _previewAge;

  bool get _askPassword => widget.askPassword ?? !EnvConfig.usesOwnBackend;

  static int? _computeAge(DateTime dob) {
    final now = DateTime.now();
    int age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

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
      final password = _askPassword ? values['password'] as String : null;
      final phone = (values['phone'] as String?)?.trim();
      final dob = values['date_of_birth'] as DateTime?;
      final age = dob != null ? _computeAge(dob) : null;

      final response = await AuthService.signUp(
        email: email,
        password: password,
        type: UserType.locataire,
        fullName: fullName,
        phone: phone,
        age: age,
        dateOfBirth: dob,
      );

      if (!mounted) return;

      if (response.session == null) {
        // Confirmation par e-mail requise : on prévient que l'annonce que la
        // personne voulait contacter l'attend (intention mémorisée, B1).
        final intent = await ContactIntentStore.peek();
        if (!mounted) return;
        _showSuccessDialog(retourAnnonce: intent != null);
      } else {
        final nav = Navigator.of(context);
        nav.pushReplacementNamed('/profile');
        resumeContactIntent(nav); // revient à l'annonce visée, s'il y en a une
      }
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

  void _showSuccessDialog({bool retourAnnonce = false}) {
    final own = !_askPassword;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Vérifiez vos e-mails'),
        content: Text(
          signupSuccessContent(
            ownBackend: own,
            proprietaire: false,
            retourAnnonce: retourAnnonce,
          ),
        ),
        actions: [
          AppButton.primary(
            // Nouveau backend : pas encore de mot de passe → « se connecter »
            // serait trompeur ; on revient à l'accueil en attendant l'e-mail.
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
    final now = DateTime.now();
    final lastDateAllowed = DateTime(now.year - 16, now.month, now.day);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Inscription Locataire'),
          leading: const BackButton(),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 500),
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
                    Text('Créez votre compte', style: AppTypography.headlineMd),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      _askPassword
                          ? 'Remplissez le formulaire ci-dessous pour créer votre compte locataire.'
                          : 'Remplissez le formulaire ci-dessous. Vous choisirez '
                                'votre mot de passe après avoir confirmé votre '
                                'adresse e-mail.',
                      style: AppTypography.bodyMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // ── Nom complet ──────────────────────────────────────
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

                    // ── E-mail ───────────────────────────────────────────
                    EmailField(
                      name: 'email',
                      required: true,
                      autofillHints: const [AutofillHints.email],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // ── Téléphone ────────────────────────────────────────
                    PhoneField(name: 'phone', labelText: 'Téléphone (facultatif)'),
                    const SizedBox(height: AppSpacing.md),

                    // ── Date de naissance ────────────────────────────────
                                        FormBuilderDateTimePicker(
                      name: 'date_of_birth',
                      inputType: InputType.date,
                      locale: const Locale('fr'),
                      format: DateFormat('dd/MM/yyyy'),
                      firstDate: DateTime(1920),
                      lastDate: lastDateAllowed,
                      // S'ouvre sur « il y a 25 ans » (et non sur la date
                      // limite des 16 ans, soit novembre 2010 : 15 ans de
                      // clics en arrière pour une personne née en 1999).
                      initialDate: defaultBirthFocusDate(
                        firstDate: DateTime(1920),
                        lastDate: lastDateAllowed,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Date de naissance (facultatif)',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        hintText: 'JJ/MM/AAAA',
                        prefixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      onChanged: (value) {
                        setState(() {
                          _previewAge = value != null
                              ? _computeAge(value)
                              : null;
                        });
                      },
                      validator: (value) {
                        if (value == null) return null;
                        final age = _computeAge(value)!;
                        if (age < 16) {
                          return 'Vous devez avoir au moins 16 ans';
                        }
                        return null;
                      },
                    ),
                    if (_previewAge != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Text(
                          'Âge : $_previewAge ans',
                          style: AppTypography.bodyMd.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),

                    if (_askPassword) ...[
                    // ── Mot de passe ─────────────────────────────────────
                    FormBuilderTextField(
                      name: 'password',
                      autofillHints: const [AutofillHints.newPassword],
                      onChanged: (_) => _revalidateIfError(const [
                        'password',
                        'password_confirm',
                      ]),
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
                        FormBuilderValidators.required(
                          errorText: 'Champ obligatoire',
                        ),
                        FormBuilderValidators.minLength(
                          6,
                          errorText: '6 caractères minimum',
                        ),
                      ]),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // ── Confirmer le mot de passe ────────────────────────
                    FormBuilderTextField(
                      name: 'password_confirm',
                      autofillHints: const [AutofillHints.newPassword],
                      onChanged: (_) =>
                          _revalidateIfError(const ['password_confirm']),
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
                    const SizedBox(height: AppSpacing.xl),
                    ],
                    AppButton.primary(
                      label: 'Créer mon compte',
                      fullWidth: true,
                      isBusy: _isLoading,
                      onPressed: _isLoading ? null : _submit,
                    ),
                  ],
                )),
              ),
            ),
          ),
        ),
      ),
    );
  }

}
