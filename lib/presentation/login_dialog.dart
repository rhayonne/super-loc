import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/forgot_password_form.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/email_field.dart';

/// **Unique** point d'entrée de connexion de l'application : un pop-up centré
/// avec fond flouté. Affiché aussi bien depuis l'accueil (clic « Se connecter »)
/// que lorsqu'une session expire / après déconnexion.
///
/// Le formulaire lui-même est le widget réutilisable [LoginCard].
///
/// - [message] : bandeau d'explication affiché sous le titre (ex. « Connectez-
///   vous ou créez un compte pour contacter le propriétaire »).
/// - [stayOnPage] : après une connexion réussie, **ne pas** rediriger vers
///   `/profile` — le pop-up se ferme et la page appelante reste telle quelle
///   (fiche d'annonce), pour qu'elle enchaîne sur l'action interrompue.
///
/// - [contactIntent] : annonce que le visiteur voulait contacter. Si — au lieu
///   de se connecter — il choisit « S'inscrire », l'intention est mémorisée
///   (voir [ContactIntentStore]) pour le ramener à l'annonce après
///   l'inscription. Par défaut (null) : l'annonce affichée par l'accueil
///   (`ContactIntentStore.viewing`), s'il y en a une.
///
/// Retourne `true` uniquement si [stayOnPage] est actif ET que la connexion a
/// réussi ; fermer le pop-up (clic dehors) ou suivre le chemin d'inscription
/// retourne `false`.
Future<bool> showConnexionDialog(
  BuildContext context, {
  String? message,
  bool stayOnPage = false,
  bool startWithForgotPassword = false,
  ContactIntent? contactIntent,
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Connexion',
    barrierColor: Colors.black.withValues(alpha: 0.20),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => const SizedBox.shrink(),
    transitionBuilder: (ctx, anim, _, _) {
      final blur = 10.0 * anim.value;
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: FadeTransition(
          opacity: anim,
          child: _ConnexionDialogContent(
            message: message,
            stayOnPage: stayOnPage,
            startWithForgotPassword: startWithForgotPassword,
            contactIntent: contactIntent,
          ),
        ),
      );
    },
  );
  return result ?? false;
}

/// Reprend l'intention « contacter ce propriétaire » mémorisée avant une
/// inscription, **une fois le visiteur connecté** (consommation unique).
///
/// - Rien de valide (absente / expirée) → ne fait rien.
/// - Pas un locataire (un propriétaire ne contacte pas) → l'intention est
///   jetée en silence : elle ne concernait pas ce compte.
/// - Chambre connue → ouvre sa fiche (`/chambre`) et dit pourquoi, pour que
///   « Entrer en contact » soit à un clic. Immeuble → un message seulement.
///
/// [loadProfile] est injectable pour les tests.
Future<void> resumeContactIntent(
  NavigatorState nav, {
  Future<UsersClient?> Function()? loadProfile,
}) async {
  final intent = await ContactIntentStore.take();
  if (intent == null) return;
  UsersClient? profile;
  try {
    profile = await (loadProfile ?? AuthService.loadCurrentProfile)();
  } catch (_) {
    return; // profil illisible : on n'impose pas de navigation incertaine
  }
  if (profile?.resolvedType != UserType.locataire) return;
  if (!nav.mounted) return;
  final cible = intent.label ??
      (intent.chambreId != null ? 'cette chambre' : 'cet immeuble');
  if (intent.chambreId != null) {
    nav.pushNamed('/chambre',
        arguments: ChambreRouteArgs(intent.chambreId!, resumeContact: true));
  }
  ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(SnackBar(
    content: Text(intent.chambreId != null
        ? 'Vous vouliez contacter « $cible » — nous reprenons votre demande.'
        : 'Vous vouliez contacter « $cible » — retrouvez l\'annonce dans '
            '« Rechercher » pour reprendre.'),
  ));
}

class _ConnexionDialogContent extends StatelessWidget {
  final String? message;
  final bool stayOnPage;
  final bool startWithForgotPassword;
  final ContactIntent? contactIntent;
  const _ConnexionDialogContent({
    this.message,
    this.stayOnPage = false,
    this.startWithForgotPassword = false,
    this.contactIntent,
  });

  @override
  Widget build(BuildContext context) {
    final rootNav = Navigator.of(context, rootNavigator: true);
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: LoginCard(
              message: message,
              startWithForgotPassword: startWithForgotPassword,
              onSuccess: () {
                if (stayOnPage) {
                  // La page appelante enchaîne elle-même sur l'action
                  // interrompue : une intention mémorisée avant doublonnerait.
                  ContactIntentStore.clear();
                  rootNav.pop(true); // fermer le pop-up, rester sur la page
                  return;
                }
                rootNav.pop(); // fermer le pop-up
                rootNav.pushReplacementNamed('/profile');
                // Revient à l'annonce visée avant l'inscription, le cas échéant.
                resumeContactIntent(rootNav);
              },
              onNavigate: (route) async {
                // Visiteur venu pour contacter une annonce et qui choisit de
                // créer un compte : on garde l'intention (B1). Seulement pour
                // le compte locataire — c'est lui qui contacte.
                final intent = contactIntent ?? ContactIntentStore.viewing;
                if (stayOnPage &&
                    intent != null &&
                    route == '/inscription-locataire') {
                  await ContactIntentStore.save(intent);
                }
                rootNav.pop();
                rootNav.pushNamed(route);
              },
              onGoHome: () {
                rootNav.pop();
                rootNav.pushNamedAndRemoveUntil('/', (r) => false);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Formulaire de connexion / sélecteur d'inscription **réutilisable**.
/// C'est le seul widget de login de l'app ; on l'affiche via
/// [showConnexionDialog]. Tous les callbacks sont optionnels.
class LoginCard extends StatefulWidget {
  /// Appelé après une connexion réussie. Par défaut, navigue vers `/profile`.
  final VoidCallback? onSuccess;

  /// Appelé pour ouvrir une route d'inscription (`/inscription-locataire` ou
  /// `/inscription-proprietaire`). Par défaut, `Navigator.pushNamed`.
  final void Function(String route)? onNavigate;

  /// Appelé par le bouton « Aller à l'accueil » sous « Se connecter ».
  /// Par défaut, navigue vers `/`.
  final VoidCallback? onGoHome;

  /// Message d'explication optionnel (pourquoi on demande de se connecter),
  /// affiché sous le titre — sur le formulaire de connexion comme sur le
  /// sélecteur d'inscription.
  final String? message;

  /// Ouvre directement sur « Mot de passe oublié » (ex. depuis la page
  /// « Lien expiré ou déjà utilisé »).
  final bool startWithForgotPassword;

  const LoginCard({
    super.key,
    this.onSuccess,
    this.onNavigate,
    this.onGoHome,
    this.message,
    this.startWithForgotPassword = false,
  });

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  final _formKey = GlobalKey<FormBuilderState>();

  bool _isLoading = false;
  bool _obscurePassword = true; // M12 : bouton afficher/masquer
  bool _isSignUp = false;
  late bool _isForgot = widget.startWithForgotPassword;
  String _lastEmail = ''; // e-mail saisi, conservé entre les vues de la carte
  String? _error; // message d'erreur affiché en ligne dans la carte

  // Converte identificador curto (ex: "super") em email completo
  String _resolveEmail(String input) {
    final trimmed = input.trim();
    if (!trimmed.contains('@')) return '$trimmed@admin.local';
    return trimmed;
  }

  /// Mémorise l'e-mail déjà tapé (seulement s'il ressemble à un e-mail : un
  /// identifiant court du type « super » ne convient pas à l'envoi d'un lien).
  void _openForgotPassword() {
    final typed =
        (_formKey.currentState?.instantValue['email'] as String?)?.trim() ?? '';
    setState(() {
      if (typed.contains('@')) _lastEmail = typed;
      _isForgot = true;
      _error = null;
    });
  }

  void _navigate(String route) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(route);
    } else {
      Navigator.of(context).pushNamed(route);
    }
  }

  void _goHome() {
    if (widget.onGoHome != null) {
      widget.onGoHome!();
    } else {
      Navigator.of(context).pushNamedAndRemoveUntil('/', (r) => false);
    }
  }

  /// Touche « Entrée » dans le champ mot de passe. On diffère la soumission
  /// hors du handler du canal de saisie (`performAction`) : sur Flutter web,
  /// lancer l'appel réseau directement dans `onSubmitted` gèle l'UI. Via un
  /// post-frame callback, « Entrée » se comporte exactement comme le clic sur
  /// « Se connecter ».
  void _onEnterPressed() {
    if (_isLoading) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isLoading) _submit();
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final values = _formKey.currentState!.value;
    final email = _resolveEmail(values['email'] as String);
    debugPrint('[login] « Se connecter » cliqué');

    setState(() {
      _isLoading = true;
      _error = null;
    });

    // Filet de sécurité supplémentaire : AuthService.signIn ne lève jamais
    // (il capture l'erreur gotrue via .catchError), mais ce try/catch garantit
    // que le spinner se réinitialise toujours et qu'aucune exception ne gèle
    // l'UI — quel que soit le déclencheur (bouton ou Entrée).
    try {
      final result = await AuthService.signIn(
        email: email,
        password: values['password'] as String,
      );

      if (!mounted) return;
      if (result.isSuccess) {
        setState(() => _isLoading = false);
        if (widget.onSuccess != null) {
          widget.onSuccess!();
        } else {
          Navigator.of(context).pushReplacementNamed('/profile');
        }
      } else {
        // Échec : message UNIQUEMENT dans le bandeau de la carte (zone
        // `liveRegion` : annoncé par les lecteurs d'écran). Un snackbar en plus
        // doublait l'information et recouvrait le formulaire.
        final message = result.errorMessage ?? 'Échec de la connexion.';
        setState(() {
          _error = message;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[login] exception inattendue dans _submit: $e');
      if (!mounted) return;
      const message = 'Une erreur est survenue. Veuillez réessayer.';
      setState(() {
        _error = message;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.borderXl,
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowTint.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: _isForgot
          ? ForgotPasswordForm(
              initialEmail: _lastEmail.isEmpty ? null : _lastEmail,
              onBack: () => setState(() => _isForgot = false),
            )
          : _isSignUp
              ? _buildSignUpPicker()
              : _buildLoginForm(),
    );
  }

  Widget _buildSignUpPicker() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'HabitaFrance',
          textAlign: TextAlign.center,
          style: AppTypography.displayMd.copyWith(color: AppColors.primary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Quel type de compte souhaitez-vous créer ?',
          textAlign: TextAlign.center,
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        if (widget.message != null) ...[
          const SizedBox(height: AppSpacing.md),
          _InfoBanner(message: widget.message!),
        ],
        const SizedBox(height: AppSpacing.xl),
        _RoleSelector(
          onTap: (type) {
            _navigate(type == UserType.proprietaire
                ? '/inscription-proprietaire'
                : '/inscription-locataire');
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        TextButton(
          onPressed: () => setState(() {
            _isSignUp = false;
            _error = null;
          }),
          child: const Text('Déjà un compte ? Se connecter'),
        ),
      ],
    );
  }

  Widget _buildLoginForm() {
    return FormBuilder(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'HabitaFrance',
            textAlign: TextAlign.center,
            style: AppTypography.displayMd.copyWith(color: AppColors.primary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Ravi de vous revoir !',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMd.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: AppSpacing.md),
            _InfoBanner(message: widget.message!),
          ],
          const SizedBox(height: AppSpacing.xl),
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Le libellé disait « IDENTIFIANT OU E-MAIL » et le champ
                // n'exigeait qu'un texte non vide — alors que la connexion
                // passe par `signInWithPassword(email:)` : un identifiant sans
                // « @ » partait au serveur pour revenir en « identifiants
                // invalides », sans jamais dire que le format était en cause.
                EmailField(
                  name: 'email',
                  labelText: 'E-mail',
                  required: true,
                  hintText: 'nom@exemple.fr',
                  // `username` d'abord : c'est lui qui relie ce champ au mot
                  // de passe pour le gestionnaire du navigateur. Avec `email`
                  // seul, il remplissait le mot de passe sans l'e-mail.
                  autofillHints: const [
                    AutofillHints.username,
                    AutofillHints.email,
                  ],
                  textInputAction: TextInputAction.next,
                  initialValue: _lastEmail.isEmpty ? null : _lastEmail,
                ),
                const SizedBox(height: AppSpacing.md),
                FormBuilderTextField(
                  name: 'password',
                  obscureText: _obscurePassword,
                  // L'erreur « Champ obligatoire » disparaît dès qu'on tape (F6),
                  // au lieu de rester affichée jusqu'au prochain envoi.
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  // No-op : empêche le unfocus automatique de « Entrée »
                  // (_finalizeEditing → unfocus) qui, sur Flutter web, déclenche un
                  // rebuild pendant lequel l'erreur de la requête est détournée et
                  // gèle l'UI. La soumission passe par onSubmitted (post-frame).
                  onEditingComplete: () {},
                  onSubmitted: (_) => _onEnterPressed(),
                  decoration: InputDecoration(
                    labelText: 'Mot de passe',
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      tooltip: _obscurePassword
                          ? 'Afficher le mot de passe'
                          : 'Masquer le mot de passe',
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  // Pas de minLength ici : à la CONNEXION le serveur est seul
                  // juge. Une règle de longueur côté client bloquait (avec un
                  // message trompeur) un ancien mot de passe plus court que la
                  // règle actuelle d'inscription.
                  validator: FormBuilderValidators.required(
                    errorText: 'Champ obligatoire',
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isLoading ? null : _openForgotPassword,
                    child: const Text('Mot de passe oublié ?'),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: AppSpacing.xl),
          AppButton.primary(
            label: 'Se connecter',
            fullWidth: true,
            isBusy: _isLoading,
            onPressed: _isLoading ? null : _submit,
          ),
          const SizedBox(height: AppSpacing.sm),
          // Bouton « Aller à l'accueil » sous « Se connecter » : permet de
          // fermer la connexion et revenir parcourir l'accueil.
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isLoading ? null : _goHome,
              icon: const Icon(Icons.home_outlined, size: 20),
              label: const Text("Aller à l'accueil"),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextButton(
            onPressed: _isLoading
                ? null
                : () => setState(() {
                      _isSignUp = true;
                      _error = null;
                    }),
            child: const Text("Pas encore de compte ? S'inscrire"),
          ),
        ],
      ),
    );
  }
}

/// Bandeau d'information (neutre) : explique pourquoi la connexion est
/// demandée. Neutre + trait de marge coloré — il informe, il n'alerte pas.
class _InfoBanner extends StatelessWidget {
  final String message;
  const _InfoBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.borderMd,
        border: Border(
          left: BorderSide(color: AppColors.primary, width: 3),
        ),
      ),
      child: Text(
        message,
        style: AppTypography.bodyMd.copyWith(color: AppColors.onSurface),
      ),
    );
  }
}

/// Bandeau d'erreur affiché en ligne dans la carte de connexion.
class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: _buildBanner(),
    );
  }

  Widget _buildBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: AppRadius.borderMd,
        border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: AppColors.error),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodyMd.copyWith(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleSelector extends StatelessWidget {
  final ValueChanged<UserType> onTap;

  const _RoleSelector({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _RoleChip(
            icon: Icons.person,
            label: 'LOCATAIRE',
            onTap: () => onTap(UserType.locataire),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: _RoleChip(
            icon: Icons.home_work,
            label: 'PROPRIÉTAIRE',
            onTap: () => onTap(UserType.proprietaire),
          ),
        ),
      ],
    );
  }
}

class _RoleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RoleChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.borderMd,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: AppRadius.borderMd,
          border: Border.all(color: AppColors.outlineVariant),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppColors.onSurfaceVariant, size: 32),
            const SizedBox(height: AppSpacing.sm),
            Text(
              label,
              style: AppTypography.labelSm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
