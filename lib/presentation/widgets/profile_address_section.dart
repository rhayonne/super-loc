import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/address_autocomplete_field.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/address_number.dart';
import 'package:habitafrance/utils/auth_error.dart';

/// Section **« Mon adresse »** de l'écran Mon Profil, commune au propriétaire
/// (bailleur) et au locataire (preneur).
///
/// Le bail doit identifier les parties **adresse comprise** : cette adresse est
/// imprimée dans le bloc « Les parties » du contrat. Elle n'est ni montrée dans
/// la messagerie ni soumise à « Ma fiche de profil » ; seules les parties d'un
/// même bail la lisent (RLS + RPC `bail_parties_adresses`).
///
/// Saisie guidée par la BAN (`AddressAutocompleteField`). La BAN ne connaît pas
/// toujours le numéro de voie : le numéro tapé est alors **conservé**
/// ([keepTypedHouseNumber]). Code postal et ville se remplissent à la sélection
/// et restent modifiables (adresse hors BAN ou saisie libre).
///
/// Enregistrement autonome (comme `PaymentMethodsSection`) : un bouton propre,
/// pas de dépendance au bouton « Sauvegarder » de la carte « Mes informations ».
class ProfileAddressSection extends StatefulWidget {
  final UsersClient? profile;

  /// Adapte seulement le texte d'intro.
  final bool isLocataire;

  /// Appelé après un enregistrement réussi (ex. pour recharger une checklist).
  final VoidCallback? onSaved;

  const ProfileAddressSection({
    super.key,
    required this.profile,
    this.isLocataire = false,
    this.onSaved,
  });

  @override
  State<ProfileAddressSection> createState() => _ProfileAddressSectionState();
}

class _ProfileAddressSectionState extends State<ProfileAddressSection> {
  final _cpCtrl = TextEditingController();
  final _villeCtrl = TextEditingController();

  /// Clé du champ d'autocomplétion : le changer le recrée avec un nouveau
  /// `initialValue` (le widget n'a pas de contrôleur exposé, et l'`Autocomplete`
  /// écrase le texte par le libellé de la suggestion).
  Key _fieldKey = UniqueKey();
  String _initialAdresse = '';

  /// Texte courant du champ, et celui d'**avant** le dernier changement : au
  /// moment du choix d'une suggestion, le champ est déjà passé au libellé de la
  /// BAN — `_previous` est alors ce que la personne avait tapé.
  String _current = '';
  String _previous = '';

  bool _enregistrement = false;

  @override
  void initState() {
    super.initState();
    _initialAdresse = widget.profile?.adresse ?? '';
    _current = _initialAdresse;
    _cpCtrl.text = widget.profile?.codePostal ?? '';
    _villeCtrl.text = widget.profile?.ville ?? '';
  }

  @override
  void dispose() {
    _cpCtrl.dispose();
    _villeCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    if (text == _current) return; // l'Autocomplete notifie parfois deux fois
    _previous = _current;
    _current = text;
  }

  void _onSuggestion(AddressSuggestion s) {
    final merged = keepTypedHouseNumber(_previous, s.label);
    _cpCtrl.text = s.postcode;
    _villeCtrl.text = s.city;
    if (merged == s.label) {
      _current = s.label;
      return;
    }
    // Le numéro tapé manquait au libellé BAN : on recrée le champ avec le texte
    // complété (sinon il afficherait le libellé sans numéro).
    setState(() {
      _initialAdresse = merged;
      _current = merged;
      _fieldKey = UniqueKey();
    });
  }

  Future<void> _enregistrer() async {
    setState(() => _enregistrement = true);
    try {
      await AuthService.updateAdresse(
        adresse: _current,
        codePostal: _cpCtrl.text,
        ville: _villeCtrl.text,
      );
      if (!mounted) return;
      _snack(
        _current.trim().isEmpty
            ? 'Adresse effacée'
            : 'Adresse enregistrée',
      );
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      _snack('Erreur lors de l\'enregistrement : ${authErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Mon adresse', style: AppTypography.titleLg),
        const SizedBox(height: AppSpacing.sm),
        Text(
          widget.isLocataire
              ? 'Votre domicile actuel. Il figure dans le bail, qui doit '
                    'identifier les deux parties. Il n\'est pas affiché dans '
                    'la messagerie.'
              : 'Votre adresse de bailleur. Elle figure dans le bail, qui '
                    'doit identifier les deux parties. Elle n\'est pas '
                    'affichée dans la messagerie.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AddressAutocompleteField(
          key: _fieldKey,
          initialValue: _initialAdresse,
          onChanged: _onChanged,
          onSuggestionSelected: _onSuggestion,
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _cpCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Code postal'),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: TextField(
                controller: _villeCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Ville'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerRight,
          child: AppButton.save(
            label: 'Enregistrer',
            onPressed: _enregistrement ? null : _enregistrer,
            isBusy: _enregistrement,
          ),
        ),
      ],
    );
  }
}
