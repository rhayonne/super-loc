import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/utils/session_guard.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/home_page.dart';
import 'package:habitafrance/presentation/users/admin/super_admin_profil.dart';
import 'package:habitafrance/presentation/users/locataires/completer_inscription_page.dart';
import 'package:habitafrance/presentation/users/locataires/locataire_profil.dart';
import 'package:habitafrance/presentation/users/proprietaires/proprietaire_profil.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';

/// Decide para onde mandar o usuário após o login.
/// Contas inativas (active = false) veem a tela de espera e são desconectadas.
/// Reage ao stream de auth para tratar refresh token inválido/expirado.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  /// Identité de la session affichée (`id|needs_completion`).
  String? _sessionKey;
  Future<UsersClient?>? _profileFuture;

  /// Le profil n'est rechargé que quand la **personne** (ou son état
  /// `needs_completion`) change — pas à chaque événement d'auth.
  ///
  /// Avant, chaque événement (`signedIn` de la reconnexion, `userUpdated`
  /// d'un changement de mot de passe, `tokenRefreshed` toutes les heures…)
  /// recréait le `Future` du `FutureBuilder` : l'écran repassait par le
  /// spinner et toute la page (Mon Profil, saisie en cours, messages de
  /// succès) était détruite puis reconstruite.
  Future<UsersClient?> _futureFor(User user) {
    final key = '${user.id}|${user.userMetadata?['needs_completion'] == true}';
    if (key != _sessionKey || _profileFuture == null) {
      _sessionKey = key;
      _profileFuture = AuthService.loadCurrentProfile();
    }
    return _profileFuture!;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: AuthService.onAuthStateChange,
      builder: (context, _) {
        final user = AuthService.currentUser;
        if (user == null) {
          _sessionKey = null;
          _profileFuture = null;
        }

        // Pas de session : on affiche l'accueil public. La connexion se fait
        // via le pop-up « Se connecter » (showConnexionDialog).
        if (user == null) return const HomePage();

        // Locataire invité qui doit encore créer son mot de passe
        if (user.userMetadata?['needs_completion'] == true) {
          return const CompleterInscriptionPage();
        }

        return FutureBuilder<UsersClient?>(
          future: _futureFor(user),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            final profile = snapshot.data;

            if (profile != null && !profile.active) {
              return _PendingActivationPage(
                email: profile.email,
                onLogout: () async {
                  await AuthService.signOut();
                  if (context.mounted) {
                    Navigator.of(context).pushReplacementNamed('/');
                  }
                },
              );
            }

            final type = profile?.resolvedType;
            final page = switch (type) {
              // L'admin de groupe fonctionne comme un propriétaire (+ config
              // entreprise — phase 2).
              UserType.proprietaire ||
              UserType.adminGroupe =>
                const ProprietaireProfilPage(),
              UserType.superAdmin => const SuperAdminProfilPage(),
              _ => const LocataireProfilPage(),
            };
            return SessionGuard(
              onTimeout: () async {
                if (context.mounted) {
                  Navigator.of(context).pushReplacementNamed('/');
                }
              },
              child: page,
            );
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _PendingActivationPage extends StatelessWidget {
  final String email;
  final VoidCallback onLogout;

  const _PendingActivationPage({
    required this.email,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.hourglass_top_rounded,
                  size: 72,
                  color: AppColors.primary,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Compte en attente d\'activation',
                  style: AppTypography.headlineMd,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Votre demande a bien été reçue pour le compte\n$email\n\n'
                  'Un administrateur examinera votre dossier et activera votre compte dans les meilleurs délais.',
                  style: AppTypography.bodyMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed: onLogout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Se déconnecter'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
