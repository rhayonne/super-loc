import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/profile_address_section.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/utils/user_message.dart';

/// Diálogo « Compléter mon adresse » : héberge la section **Mon adresse** de
/// Mon Profil (saisie guidée BAN, numéro conservé) sans quitter l'écran en cours
/// — ex. l'aperçu du bail, où l'adresse manquante bloque la signature.
///
/// Ne charge et n'affiche que **le profil de l'utilisateur courant**. Rend
/// `true` si l'adresse a été enregistrée.
Future<bool> showCompleteAddressDialog(
  BuildContext context, {
  required bool isLocataire,
  Future<UsersClient?> Function()? loadProfile,
  Widget Function(UsersClient? profile, VoidCallback onSaved)? sectionBuilder,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: _CompleteAddressBody(
          isLocataire: isLocataire,
          loadProfile: loadProfile ?? AuthService.loadCurrentProfile,
          sectionBuilder: sectionBuilder,
        ),
      ),
    ),
  );
  return saved ?? false;
}

class _CompleteAddressBody extends StatefulWidget {
  final bool isLocataire;
  final Future<UsersClient?> Function() loadProfile;
  final Widget Function(UsersClient? profile, VoidCallback onSaved)?
  sectionBuilder;
  const _CompleteAddressBody({
    required this.isLocataire,
    required this.loadProfile,
    this.sectionBuilder,
  });

  @override
  State<_CompleteAddressBody> createState() => _CompleteAddressBodyState();
}

class _CompleteAddressBodyState extends State<_CompleteAddressBody> {
  late final Future<UsersClient?> _profile = widget.loadProfile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UsersClient?>(
      future: _profile,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 160,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text(userMessage(snap.error!)),
          );
        }
        void onSaved() => Navigator.of(context).pop(true);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              widget.sectionBuilder?.call(snap.data, onSaved) ??
                  ProfileAddressSection(
                    profile: snap.data,
                    isLocataire: widget.isLocataire,
                    onSaved: onSaved,
                  ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Fermer'),
              ),
            ],
          ),
        );
      },
    );
  }
}
