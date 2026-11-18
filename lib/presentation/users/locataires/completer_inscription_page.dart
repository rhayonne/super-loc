import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:habitafrance/utils/auth_error.dart';

final _dateFmt = DateFormat('dd/MM/yyyy');

/// Page de complétion de profil pour un locataire invité par un propriétaire.
/// Pré-remplit les champs avec les données saisies par le propriétaire.
/// Le locataire doit choisir un mot de passe pour finaliser son compte.
/// Phrase « qui a créé ce profil » de /completer-inscription, à partir des
/// métadonnées posées par `invite-locataire` (`invited_by_name`,
/// `invited_by_role`, lus côté serveur depuis le profil de l'appelant).
/// Super admin → « Un administrateur » (son nom n'a pas de sens pour l'invité) ;
/// comptes anciens sans métadonnée → formulation neutre (on ne sait pas si c'est
/// un propriétaire ou un administrateur).
@visibleForTesting
String invitationCreatorSentence({String? name, String? role}) {
  if (role == 'super_admin') return 'Un administrateur a créé un profil pour vous.';
  final n = (name ?? '').trim();
  if (n.isNotEmpty) return '$n a créé un profil pour vous.';
  return 'Un profil a été créé pour vous.';
}

/// Lit `invited_by_name` / `invited_by_role` de la session courante.
({String? name, String? role}) _readInviterFromSession() {
  try {
    final m = AuthService.currentUser?.userMetadata;
    String? str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    return (name: str(m?['invited_by_name']), role: str(m?['invited_by_role']));
  } catch (_) {
    // Supabase non initialisé (tests) : texte neutre, jamais une page cassée.
    return (name: null, role: null);
  }
}

class CompleterInscriptionPage extends StatefulWidget {
  /// Chargement du profil — injectable pour les tests.
  /// Défaut : [AuthService.loadCurrentProfile].
  final Future<UsersClient?> Function()? profileLoader;

  /// Qui a créé le profil — injectable pour les tests.
  /// Défaut : métadonnées de la session ([AuthService.currentUser]).
  final ({String? name, String? role}) Function()? inviterReader;

  const CompleterInscriptionPage({
    super.key,
    this.profileLoader,
    this.inviterReader,
  });

  @override
  State<CompleterInscriptionPage> createState() =>
      _CompleterInscriptionPageState();
}

class _CompleterInscriptionPageState extends State<CompleterInscriptionPage> {
  final _formKey = GlobalKey<FormBuilderState>();
  late Future<UsersClient?> _profileFuture;
  bool _isLoading = false;
  bool _obscurePwd = true;
  bool _obscureConfirm = true;
  DateTime? _selectedDob;

  int? get _previewAge =>
      _selectedDob != null ? _computeAge(_selectedDob!) : null;

  @override
  void initState() {
    super.initState();
    _profileFuture = (widget.profileLoader ?? AuthService.loadCurrentProfile)();
  }

  static int _computeAge(DateTime dob) {
    final now = DateTime.now();
    int age = now.year - dob.year;
    if (now.month < dob.month ||
        (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    // Date de naissance : ouvre sur « il y a 25 ans » SANS rien pré-sélectionner
    // (la personne ne s'est pas choisi cette date), et sans raccourcis
    // « Aujourd'hui / Demain » qui n'ont aucun sens ici.
    final picked = await showAppBirthDatePicker(
      context,
      initial: _selectedDob,
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year - 16, now.month, now.day),
    );
    if (picked != null && mounted) setState(() => _selectedDob = picked);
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

  Future<void> _submit(UsersClient profile) async {
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final values = _formKey.currentState!.value;

    setState(() => _isLoading = true);
    try {
      final password = values['password'] as String;
      final fullName = (values['full_name'] as String).trim();
      final rawPhone = (values['phone'] as String?)?.trim();
      final phone = (rawPhone?.isEmpty ?? true) ? null : rawPhone;
      final dob = _selectedDob;

      // Définit le mot de passe et retire le flag needs_completion
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(
          password: password,
          data: {'needs_completion': false},
        ),
      );

      // Met à jour le profil Users_Client
      await AuthService.updateProfile(
        fullName: fullName,
        phone: phone,
        age: dob != null ? _computeAge(dob) : null,
        dateOfBirth: dob,
      );

      if (mounted) {
        Navigator.of(context).pushReplacementNamed('/profile');
      }
    } catch (e) {
      _showError(authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _creatorSentence() {
    final who = (widget.inviterReader ?? _readInviterFromSession)();
    return invitationCreatorSentence(name: who.name, role: who.role);
  }

  void _showError(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UsersClient?>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final profile = snapshot.data;
        if (profile == null) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.link_off,
                      size: 64,
                      color: AppColors.error,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Lien invalide ou expiré',
                      style: AppTypography.titleLg,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Votre invitation a expiré : demandez à la personne qui '
                      'vous a invité de la renvoyer.',
                      style: AppTypography.bodyMd.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    FilledButton(
                      onPressed: () =>
                          Navigator.of(context).pushReplacementNamed('/'),
                      child: const Text("Aller à l'accueil"),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: Scaffold(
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Complétez votre inscription',
                          style: AppTypography.headlineMd,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '${_creatorSentence()} '
                          'Créez votre mot de passe pour finaliser votre compte.',
                          style: AppTypography.bodyMd.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // ── E-mail (lecture seule) ───────────────────────
                        _label('E-MAIL'),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainerLow,
                            borderRadius: AppRadius.borderSm,
                            border:
                                Border.all(color: AppColors.outlineVariant),
                          ),
                          child: Text(
                            profile.email,
                            style: AppTypography.bodyMd,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Nom complet (pré-rempli) ─────────────────────
                        _label('NOM COMPLET'),
                        FormBuilderTextField(
                          name: 'full_name',
                          onChanged: (_) => _revalidateIfError(const ['full_name']),
                          initialValue: profile.fullName ?? '',
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            hintText: 'Jean Dupont',
                          ),
                          validator: FormBuilderValidators.required(
                            errorText: 'Champ obligatoire',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Téléphone (pré-rempli si fourni) ────────────
                        _label('TÉLÉPHONE (facultatif)'),
                        PhoneField(
                          name: 'phone',
                          initialValue: profile.phone,
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Date de naissance ────────────────────────────
                        _label('DATE DE NAISSANCE (facultatif)'),
                        InkWell(
                          onTap: _pickDob,
                          borderRadius: AppRadius.borderSm,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLowest,
                              borderRadius: AppRadius.borderSm,
                              border: Border.all(color: AppColors.primary),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _selectedDob != null
                                        ? _dateFmt.format(_selectedDob!)
                                        : 'Sélectionner une date',
                                    style: AppTypography.bodyMd.copyWith(
                                      color: _selectedDob == null
                                          ? AppColors.onSurfaceVariant
                                              .withValues(alpha: 0.5)
                                          : null,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.calendar_today_outlined,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                              ],
                            ),
                          ),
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

                        // ── Mot de passe ─────────────────────────────────
                        _label('MOT DE PASSE'),
                        // La règle est annoncée AVANT la saisie.
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.sm,
                          ),
                          child: Text(
                            PasswordRules.hint,
                            style: AppTypography.bodyMd.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        FormBuilderTextField(
                          name: 'password',
                          onChanged: (_) => _revalidateIfError(const ['password', 'password_confirm']),
                          obscureText: _obscurePwd,
                          decoration: InputDecoration(
                            hintText: '••••••••',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePwd
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              tooltip: _obscurePwd
                                  ? 'Afficher le mot de passe'
                                  : 'Masquer le mot de passe',
                              onPressed: () =>
                                  setState(() => _obscurePwd = !_obscurePwd),
                            ),
                          ),
                          validator: PasswordRules.validateNew,
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Confirmer le mot de passe ────────────────────
                        _label('CONFIRMER LE MOT DE PASSE'),
                        FormBuilderTextField(
                          name: 'password_confirm',
                          onChanged: (_) => _revalidateIfError(const ['password_confirm']),
                          obscureText: _obscureConfirm,
                          decoration: InputDecoration(
                            hintText: '••••••••',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureConfirm
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              tooltip: _obscureConfirm
                                  ? 'Afficher le mot de passe'
                                  : 'Masquer le mot de passe',
                              onPressed: () => setState(
                                () => _obscureConfirm = !_obscureConfirm,
                              ),
                            ),
                          ),
                          validator: (val) =>
                              PasswordRules.validateConfirmation(
                            val,
                            _formKey.currentState?.fields['password']?.value
                                as String?,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed:
                                _isLoading ? null : () => _submit(profile),
                            child: _isLoading
                                ? SizedBox(
                                    height: 22,
                                    width: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: AppColors.onPrimary,
                                    ),
                                  )
                                : const Text('Finaliser mon inscription'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(
          text,
          style: AppTypography.labelSm.copyWith(
            color: AppColors.onSurfaceVariant,
            letterSpacing: 1.2,
          ),
        ),
      );
}
