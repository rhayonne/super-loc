import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/user_location_service.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/presentation/widgets/address_autocomplete_field.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:latlong2/latlong.dart';

/// Point de départ choisi pour un itinéraire — le point plus un libellé pour
/// l'afficher dans le bandeau de résultat (« Depuis <label> »).
class ItineraryOrigin {
  final LatLng point;
  final String label;
  const ItineraryOrigin({required this.point, required this.label});
}

/// Boîte « D'où partez-vous ? » ouverte par le bouton **Itinéraire** d'une
/// fiche de la carte. Deux façons d'obtenir un point de départ :
///   1. **Ma position actuelle** — `UserLocationService`, qui déclenche
///      l'invite d'autorisation propre à l'appareil (navigateur web, ou
///      système sur mobile/desktop). Un texte de contexte est affiché
///      **avant** ce bouton : présenter la demande évite qu'elle tombe comme
///      une boîte système sans explication, ce qui fait grimper le taux de
///      refus.
///   2. **Une adresse** — `AddressAutocompleteField`, déjà utilisé pour le
///      cadastre d'un immeuble ; on récupère les coordonnées de la suggestion
///      choisie sans second appel réseau.
///
/// Retourne `null` si l'utilisateur annule.
Future<ItineraryOrigin?> showItineraryOriginDialog(BuildContext context) {
  return showDialog<ItineraryOrigin>(
    context: context,
    builder: (ctx) => const _ItineraryOriginDialog(),
  );
}

class _ItineraryOriginDialog extends StatefulWidget {
  const _ItineraryOriginDialog();

  @override
  State<_ItineraryOriginDialog> createState() => _ItineraryOriginDialogState();
}

class _ItineraryOriginDialogState extends State<_ItineraryOriginDialog> {
  bool _locating = false;
  String? _locationError;
  AddressSuggestion? _selectedAddress;

  Future<void> _useCurrentPosition() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    final result = await UserLocationService.getCurrentPosition();
    if (!mounted) return;
    if (result.isSuccess) {
      Navigator.pop(
        context,
        ItineraryOrigin(point: result.position!, label: 'votre position'),
      );
      return;
    }
    setState(() {
      _locating = false;
      _locationError = _messageFor(result.failure!);
    });
  }

  String _messageFor(UserLocationFailure failure) => switch (failure) {
    UserLocationFailure.serviceDisabled =>
      'La localisation est désactivée sur cet appareil — activez-la dans '
          'les réglages, ou indiquez une adresse ci-dessous.',
    UserLocationFailure.permissionDenied =>
      'Autorisation refusée — vous pouvez réessayer, ou indiquer une '
          'adresse ci-dessous.',
    UserLocationFailure.permissionDeniedForever =>
      'Autorisation bloquée définitivement pour ce site/cette app — '
          'autorisez-la dans les réglages de votre navigateur ou de votre '
          'appareil, ou indiquez une adresse ci-dessous.',
    UserLocationFailure.timeout =>
      'La position n\'a pas pu être obtenue à temps — réessayez, ou '
          'indiquez une adresse ci-dessous.',
    UserLocationFailure.unknown =>
      'Impossible d\'obtenir votre position — indiquez une adresse '
          'ci-dessous.',
  };

  void _confirmAddress() {
    final s = _selectedAddress;
    if (s == null || !s.hasCoordinates) return;
    Navigator.pop(
      context,
      ItineraryOrigin(point: LatLng(s.latitude!, s.longitude!), label: s.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    // AlertDialog ne borne pas la largeur de son contenu à l'écran — sur un
    // mobile étroit, un `SizedBox(width: 360)` fixe déborderait au lieu de se
    // resserrer (l'`insetPadding` du dialogue laisse ~576px de large max, mais
    // rien n'empêche le contenu de vouloir plus).
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = (screenWidth - 80).clamp(240.0, 360.0);
    return AlertDialog(
      title: const Text('D\'où partez-vous ?'),
      // `AlertDialog.content` n'est pas scrollable par défaut : sur un
      // mobile bas (ou dès que le clavier grignote la moitié de l'écran pour
      // le champ d'adresse), la colonne — texte + bouton + séparateur +
      // champ — débordait verticalement. `SingleChildScrollView` fait défiler
      // plutôt que déborder.
      content: SingleChildScrollView(
        child: SizedBox(
          width: dialogWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pour tracer l\'itinéraire jusqu\'à cette annonce, indiquez '
                'votre point de départ.',
                style: AppTypography.bodyMd.copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton.primary(
                label: 'Utiliser ma position actuelle',
                icon: Icons.my_location,
                size: AppButtonSize.compact,
                fullWidth: true,
                isBusy: _locating,
                onPressed: _locating ? null : _useCurrentPosition,
              ),
              if (_locationError != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    _locationError!,
                    style: AppTypography.labelSm.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Row(
                  children: [
                    Expanded(child: Divider(color: AppColors.outlineVariant)),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: Text(
                        'ou',
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(child: Divider(color: AppColors.outlineVariant)),
                  ],
                ),
              ),
              AddressAutocompleteField(
                initialValue: '',
                onChanged: (_) => setState(() => _selectedAddress = null),
                onSuggestionSelected: (s) =>
                    setState(() => _selectedAddress = s),
              ),
            ],
          ),
        ),
      ),
      actions: [
        AppButton.cancel(
          label: 'Annuler',
          onPressed: () => Navigator.pop(context),
        ),
        AppButton.primary(
          label: 'Valider',
          onPressed: _selectedAddress?.hasCoordinates == true
              ? _confirmAddress
              : null,
        ),
      ],
    );
  }
}
