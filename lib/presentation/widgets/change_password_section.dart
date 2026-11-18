import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Section « Mot de passe » de **Mon Profil** (propriétaire et locataire) :
/// ancien mot de passe + nouveau + confirmation.
///
/// L'ancien est vérifié (POST direct à GoTrue, sans toucher à la session) avant
/// d'appliquer le nouveau — voir [PasswordService.changePassword]. À poser dans
/// un `ProfileSectionCard`.
class ChangePasswordSection extends StatefulWidget {
  /// Changement effectif — injectable pour les tests.
  /// Défaut : [PasswordService.changePassword].
  final Future<PasswordResult> Function({
    required String current,
    required String next,
  })? changer;

  const ChangePasswordSection({super.key, this.changer});

  @override
  State<ChangePasswordSection> createState() => _ChangePasswordSectionState();
}

class _ChangePasswordSectionState extends State<ChangePasswordSection> {
  // Non-final : après un succès on le remplace pour repartir d'un formulaire
  // neuf (champs vides, sans erreurs ni état « touché »).
  var _formKey = GlobalKey<FormBuilderState>();
  bool _busy = false;
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  String? _error;
  String? _success;

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final v = _formKey.currentState!.value;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    final change = widget.changer ?? PasswordService.changePassword;
    // Aucune exception ne doit s'échapper (écran figé en « busy », erreur non
    // gérée) : tout échec devient un message français.
    PasswordResult result;
    try {
      result = await change(
        current: v['current'] as String,
        next: v['password'] as String,
      );
    } catch (_) {
      result = const PasswordResult.failure(
        'Impossible de modifier le mot de passe. Réessayez.',
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _success = result.message;
        // Nouveau formulaire = champs vidés, sans « Veuillez saisir… » qui
        // surgirait d'un `reset()` (qui compte comme une interaction).
        _formKey = GlobalKey<FormBuilderState>();
        _showCurrent = false;
        _showNew = false;
        _showConfirm = false;
      } else {
        _error = result.message;
      }
    });
    if (result.ok) {
      // Bandeau (persistant) + snackbar : le bandeau reste dans la section,
      // le snackbar se voit même si la section est hors de l'écran.
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(result.message)));
    }
  }

  /// Toute édition efface les messages périmés (erreur serveur « Ancien mot de
  /// passe incorrect. », succès précédent) ; les erreurs de champ, elles, sont
  /// revalidées à la volée (`autovalidateMode`).
  void _onEdited() {
    if (_error == null && _success == null) return;
    setState(() {
      _error = null;
      _success = null;
    });
  }

  /// Revalide un champ déjà touché quand un champ dont il dépend change
  /// (confirmation ↔ nouveau ↔ actuel) : sans cela, « Les deux mots de passe
  /// ne correspondent pas » resterait affiché une fois les deux alignés.
  void _revalidate(List<String> names) {
    for (final n in names) {
      final f = _formKey.currentState?.fields[n];
      if (f != null && (f.value as String? ?? '').isNotEmpty) f.validate();
    }
  }

  Widget _banner(String message, Color color, IconData icon) => Container(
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

  InputDecoration _decoration(String label, bool visible, VoidCallback toggle) =>
      InputDecoration(
        labelText: label,
        suffixIcon: IconButton(
          tooltip: visible ? 'Masquer' : 'Afficher',
          icon: Icon(visible ? Icons.visibility : Icons.visibility_off),
          onPressed: toggle,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FormBuilder(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      onChanged: _onEdited,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mot de passe', style: AppTypography.titleLg),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Pour changer votre mot de passe, saisissez l\'actuel puis le '
            'nouveau. ${PasswordRules.hint}',
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          FormBuilderTextField(
            name: 'current',
            obscureText: !_showCurrent,
            enabled: !_busy,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.next,
            onChanged: (_) => _revalidate(['password']),
            decoration: _decoration(
              'Mot de passe actuel',
              _showCurrent,
              () => setState(() => _showCurrent = !_showCurrent),
            ),
            validator: (v) => (v ?? '').isEmpty
                ? 'Veuillez saisir votre mot de passe actuel.'
                : null,
          ),
          const SizedBox(height: AppSpacing.md),
          FormBuilderTextField(
            name: 'password',
            obscureText: !_showNew,
            enabled: !_busy,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            onChanged: (_) => _revalidate(['confirm']),
            decoration: _decoration(
              'Nouveau mot de passe',
              _showNew,
              () => setState(() => _showNew = !_showNew),
            ),
            validator: (v) {
              final rule = PasswordRules.validateNew(v);
              if (rule != null) return rule;
              final current =
                  _formKey.currentState?.fields['current']?.value as String?;
              if (v == current) {
                return "Le nouveau mot de passe doit être différent de l'actuel.";
              }
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.md),
          FormBuilderTextField(
            name: 'confirm',
            obscureText: !_showConfirm,
            enabled: !_busy,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: _decoration(
              'Confirmer le nouveau mot de passe',
              _showConfirm,
              () => setState(() => _showConfirm = !_showConfirm),
            ),
            validator: (v) => PasswordRules.validateConfirmation(
              v,
              _formKey.currentState?.fields['password']?.value as String?,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _banner(_error!, AppColors.error, Icons.error_outline),
          ],
          if (_success != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _banner(_success!, AppColors.success, Icons.check_circle_outline),
          ],
          const SizedBox(height: AppSpacing.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton.save(
              label: 'Modifier le mot de passe',
              icon: Icons.lock_outline,
              isBusy: _busy,
              onPressed: _submit,
            ),
          ),
        ],
      ),
    );
  }
}
