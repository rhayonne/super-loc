import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/presentation/widgets/address_autocomplete_field.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_radius.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/presentation/users/proprietaires/bail_pdf_data.dart'
    show joinAddress;
import 'package:habitafrance/theme/app_button_sizes.dart';
import 'package:habitafrance/utils/address_number.dart';
import 'package:habitafrance/utils/address_street.dart';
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
/// **Lecture d'abord** (même motif que « Mes informations ») : une adresse déjà
/// enregistrée s'affiche en lecture avec un bouton **« Modifier »** ; les
/// champs ne s'ouvrent qu'à la demande (« Annuler » / « Enregistrer »).
/// Sans adresse, on arrive directement en saisie.
///
/// Le champ « Adresse » ne garde que **la voie** (numéro compris) : code postal
/// et ville ont leurs propres champs — le bail recolle les trois
/// (`joinAddress`), les répéter dans « Adresse » les affichait deux fois.
///
/// Enregistrement autonome (comme `PaymentMethodsSection`) : un bouton propre,
/// pas de dépendance au bouton « Enregistrer » de la carte « Mes informations ».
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

  /// Valeurs enregistrées (lecture + retour de « Annuler »).
  String _savedAdresse = '';
  String _savedCp = '';
  String _savedVille = '';

  /// Mode édition : d'emblée seulement s'il n'y a encore aucune adresse.
  bool _editing = true;

  @override
  void initState() {
    super.initState();
    _savedAdresse = widget.profile?.adresse ?? '';
    _savedCp = widget.profile?.codePostal ?? '';
    _savedVille = widget.profile?.ville ?? '';
    _editing = _savedAdresse.trim().isEmpty;
    _loadFields();
  }

  /// Remet les champs sur les valeurs enregistrées.
  void _loadFields() {
    // Une adresse déjà enregistrée avec CP + ville collés (« … 14000 Caen »)
    // les montrerait deux fois : on n'ouvre en édition que la voie, quand la
    // queue est exactement le code postal + la ville enregistrés.
    final rue = streetOnly(_savedAdresse, postcode: _savedCp, city: _savedVille);
    _initialAdresse = rue;
    _current = rue;
    _previous = rue;
    _cpCtrl.text = _savedCp;
    _villeCtrl.text = _savedVille;
    _fieldKey = UniqueKey();
  }

  void _startEdit() => setState(() {
        _loadFields();
        _editing = true;
      });

  void _cancelEdit() => setState(() {
        _loadFields();
        _editing = false;
      });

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
    // Seulement la voie : CP et ville vont dans leurs propres champs.
    final street =
        streetOnly(merged, postcode: s.postcode, city: s.city);
    _cpCtrl.text = s.postcode;
    _villeCtrl.text = s.city;
    if (street == s.label) {
      _current = s.label;
      return;
    }
    // Le libellé BAN affiché (avec CP + ville, ou sans le numéro tapé) n'est pas
    // ce qu'on enregistre : on recrée le champ avec la voie seule.
    setState(() {
      _initialAdresse = street;
      _current = street;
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
      setState(() {
        _savedAdresse = _current.trim();
        _savedCp = _cpCtrl.text.trim();
        _savedVille = _villeCtrl.text.trim();
        _editing = _savedAdresse.isEmpty;
      });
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
    final intro = Text(
      widget.isLocataire
          ? 'Votre domicile actuel. Il figure dans le bail, qui doit '
                'identifier les deux parties. Il n\'est pas affiché dans '
                'la messagerie.'
          : 'Votre adresse de bailleur. Elle figure dans le bail, qui '
                'doit identifier les deux parties. Elle n\'est pas '
                'affichée dans la messagerie.',
      style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Mon adresse', style: AppTypography.titleLg)),
            if (!_editing)
              AppButton.edit(
                key: const ValueKey('adresse-modifier'),
                label: 'Modifier',
                size: AppButtonSize.compact,
                onPressed: _startEdit,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        intro,
        const SizedBox(height: AppSpacing.lg),
        if (!_editing)
          Container(
            key: const ValueKey('adresse-lecture'),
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
            child: Text(
              joinAddress(_savedAdresse, _savedCp, _savedVille),
              style: AppTypography.bodyMd,
            ),
          )
        else ...[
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
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (_savedAdresse.trim().isNotEmpty)
                  AppButton.cancel(
                    key: const ValueKey('adresse-annuler'),
                    label: 'Annuler',
                    onPressed: _enregistrement ? null : _cancelEdit,
                  ),
                AppButton.save(
                  key: const ValueKey('adresse-enregistrer'),
                  label: 'Enregistrer',
                  onPressed: _enregistrement ? null : _enregistrer,
                  isBusy: _enregistrement,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
