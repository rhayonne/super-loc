import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/change_password_section.dart';
import 'package:habitafrance/presentation/widgets/app_top_bar.dart';
import 'package:habitafrance/presentation/widgets/payment_methods_section.dart';
import 'package:habitafrance/presentation/widgets/profile_address_section.dart';
import 'package:habitafrance/presentation/widgets/profile_edit_guard.dart';
import 'package:habitafrance/presentation/widgets/profile_section_card.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:habitafrance/presentation/widgets/profile_visibility_section.dart';
import 'package:habitafrance/presentation/widgets/relances_auto_section.dart';
import 'package:habitafrance/presentation/widgets/theme_picker.dart';
import 'package:habitafrance/presentation/widgets/phone_missing_hint.dart';
import 'package:habitafrance/utils/phone_field.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/presentation/widgets/app_error_state.dart';

class MonProfilProprietairePage extends StatefulWidget {
  const MonProfilProprietairePage({super.key});

  @override
  State<MonProfilProprietairePage> createState() =>
      _MonProfilProprietairePageState();
}

class _MonProfilProprietairePageState extends State<MonProfilProprietairePage> {
  late Future<UsersClient?> _profileFuture;

  @override
  void initState() {
    super.initState();
    _profileFuture = AuthService.loadCurrentProfile();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UsersClient?>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error!,
            title: 'Impossible de charger votre profil.',
            onRetry: () {
              final f = AuthService.loadCurrentProfile();
              setState(() {
                _profileFuture = f;
              });
            },
          );
        }
        return _ProfilForm(profile: snapshot.data);
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _ProfilForm extends StatefulWidget {
  final UsersClient? profile;
  const _ProfilForm({required this.profile});

  @override
  State<_ProfilForm> createState() => _ProfilFormState();
}

class _ProfilFormState extends State<_ProfilForm> {
  bool _isEditing = false;
  bool _isSaving = false;

  late final TextEditingController _nameCtrl;

  late String _displayName;
  late String _displayPhone;

  GlobalKey<FormBuilderState> _phoneFormKey = GlobalKey<FormBuilderState>();

  static final _dateFmt = DateFormat('dd/MM/yyyy');

  @override
  void initState() {
    super.initState();
    _displayName = widget.profile?.fullName ?? '';
    _displayPhone = widget.profile?.phone ?? '';
    _nameCtrl = TextEditingController(text: _displayName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleEdit() async {
    if (_isEditing) {
      // Annuler avec des saisies non enregistrées : on demande avant de jeter.
      final choice = await askBeforeLeavingProfileEdit(
        context,
        dirty: profileEditIsDirty(
          name: _nameCtrl.text,
          savedName: _displayName,
          phone: PhoneField.fullNumberFromState(
              _phoneFormKey.currentState, 'phone'),
          savedPhone: _displayPhone,
        ),
      );
      if (!mounted || choice == UnsavedChoice.cancel) return;
      if (choice == UnsavedChoice.save) {
        await _save(); // en cas d'échec, on reste en édition (saisies gardées)
        return;
      }
      _nameCtrl.text = _displayName;
      // Recreating the key destroys and rebuilds the FormBuilder, resetting
      // the PhoneField to _displayPhone.
      setState(() {
        _isEditing = false;
        _phoneFormKey = GlobalKey<FormBuilderState>();
      });
    } else {
      setState(() => _isEditing = true);
    }
  }

  Future<void> _save() async {
    final newName = _nameCtrl.text.trim();
    final newPhone =
        PhoneField.fullNumberFromState(_phoneFormKey.currentState, 'phone') ??
        '';
    setState(() => _isSaving = true);
    try {
      await AuthService.updateProfile(
        fullName: newName,
        phone: newPhone.isEmpty ? null : newPhone,
      );
      if (!mounted) return;
      setState(() {
        _displayName = newName;
        _displayPhone = newPhone;
        _isEditing = false;
        _isSaving = false;
        // Recreate key so the field reinitialises with the newly saved value.
        _phoneFormKey = GlobalKey<FormBuilderState>();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profil mis à jour')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      // Un doublon de téléphone remonte en 23505 : le traduire plutôt que
      // d'afficher « duplicate key value violates unique constraint… ».
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(authErrorMessage(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final email = profile?.email ?? AuthService.currentUser?.email ?? '';
    final createdAt = profile?.createdAt;
    final initial = (_displayName.isNotEmpty ? _displayName : email)
        .substring(0, 1)
        .toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Barre de titre : le widget standard du système ───────────────────
        AppTopBar(
          title: 'Mon Profil',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(_isEditing ? Icons.close : Icons.edit_outlined),
                tooltip: _isEditing ? 'Annuler' : 'Modifier',
                color: _isEditing ? AppColors.error : null,
                onPressed: _toggleEdit,
              ),
              IconButton(
                icon: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.save_outlined,
                        color: _isEditing
                            ? AppColors.primary
                            : AppColors.onSurfaceVariant.withValues(
                                alpha: 0.35,
                              ),
                      ),
                tooltip: 'Sauvegarder',
                onPressed: _isEditing && !_isSaving ? _save : null,
              ),
            ],
          ),
        ),

        // ── Corps : une carte par sujet ─────────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Mes informations ──────────────────────────────────
                    ProfileSectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mes informations',
                            style: AppTypography.titleLg,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          Center(
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                CircleAvatar(
                                  radius: 44,
                                  backgroundColor: AppColors.primaryFixed,
                                  child: Text(
                                    initial,
                                    style: AppTypography.headlineMd.copyWith(
                                      color: AppColors.onPrimaryFixedVariant,
                                    ),
                                  ),
                                ),
                                if (_isEditing)
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.surfaceContainerLowest,
                                        width: 2,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.edit,
                                      size: 14,
                                      color: AppColors.onPrimary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          _fieldLabel('NOM COMPLET'),
                          // Lecture : même champ statique que e-mail/téléphone.
                          if (_isEditing)
                            TextField(
                              controller: _nameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                hintText: 'Jean Dupont',
                              ),
                            )
                          else
                            _staticField(
                              _nameCtrl.text.trim().isEmpty
                                  ? '—'
                                  : _nameCtrl.text,
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          _fieldLabel('E-MAIL'),
                          _staticField(email),
                          const SizedBox(height: AppSpacing.lg),
                          _fieldLabel('TÉLÉPHONE'),
                          if (_isEditing)
                            FormBuilder(
                              key: _phoneFormKey,
                              child: PhoneField(
                                name: 'phone',
                                initialValue: _displayPhone,
                              ),
                            )
                          else
                            _staticField(
                              _displayPhone.isEmpty ? '—' : _displayPhone,
                            ),
                          // Téléphone vide (ex. écarté à la confirmation d'e-mail
                          // car déjà utilisé) : on suggère de le renseigner.
                          if (!_isEditing)
                            PhoneMissingHint(
                              phone: _displayPhone,
                              onAdd: () => setState(() => _isEditing = true),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          _fieldLabel('TYPE DE COMPTE'),
                          _staticField('Propriétaire'),
                          if (createdAt != null) ...[
                            const SizedBox(height: AppSpacing.lg),
                            _fieldLabel('MEMBRE DEPUIS'),
                            _staticField(_dateFmt.format(createdAt)),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: AppRadius.borderMd,
                              border: Border.all(
                                color: AppColors.outlineVariant,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: AppColors.onSurfaceVariant,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    "Pour modifier votre adresse e-mail, "
                                    "contactez l'administrateur de la "
                                    "plateforme. Votre mot de passe se change "
                                    "plus bas, dans « Mot de passe ».",
                                    style: AppTypography.bodyMd.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mon adresse (imprimée dans le bail) ───────────────
                    ProfileSectionCard(
                      child: ProfileAddressSection(profile: profile),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Ma fiche de profil (ce que voient les locataires) ──
                    ProfileSectionCard(
                      child: ProfileVisibilitySection(
                        profile: profile,
                        audience: 'aux locataires qui vous contactent',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mes moyens de paiement (comment je reçois) ────────
                    const ProfileSectionCard(child: PaymentMethodsSection()),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Relances automatiques (activées par défaut) ───────
                    const ProfileSectionCard(child: RelancesAutoSection()),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Mot de passe ──────────────────────────────────────
                    const ProfileSectionCard(child: ChangePasswordSection()),
                    const SizedBox(height: AppSpacing.lg),

                    // ── Apparence ─────────────────────────────────────────
                    const ProfileSectionCard(child: ThemePickerSection()),
                    const SizedBox(height: AppSpacing.xl),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text,
      style: AppTypography.labelSm.copyWith(
        color: AppColors.onSurfaceVariant,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _staticField(String value) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: 14,
    ),
    decoration: BoxDecoration(
      color: AppColors.surfaceContainerLow,
      borderRadius: AppRadius.borderSm,
      border: Border.all(color: AppColors.outlineVariant),
    ),
    child: Text(value, style: AppTypography.bodyMd),
  );
}
