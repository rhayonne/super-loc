import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:habitafrance/presentation/widgets/action_snack.dart';
import 'package:habitafrance/data/datasources/address_search.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/charges_reference.dart';
import 'package:habitafrance/data/datasources/commons_seeder.dart';
import 'package:habitafrance/data/datasources/immeuble_charges.dart';
import 'package:habitafrance/data/datasources/immeuble_lots.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/inventaire.dart';
import 'package:habitafrance/data/datasources/reference.dart';
import 'package:habitafrance/data/models/address_suggestion.dart';
import 'package:habitafrance/data/models/charge_reference.dart';
import 'package:habitafrance/data/models/immeuble_charge.dart';
import 'package:habitafrance/data/models/immeuble_draft.dart';
import 'package:habitafrance/data/immeuble_form_dirty.dart';
import 'package:habitafrance/presentation/widgets/pieces_communes_selector.dart';
import 'package:habitafrance/data/models/immeuble_lot.dart';
import 'package:habitafrance/data/models/immeuble_type.dart';
import 'package:habitafrance/data/models/immeubles.dart';
import 'package:habitafrance/data/models/inventaire.dart';
import 'package:habitafrance/presentation/widgets/address_autocomplete_field.dart';
import 'package:habitafrance/presentation/widgets/app_button.dart';
import 'package:habitafrance/presentation/widgets/charges_selector.dart';
import 'package:habitafrance/presentation/widgets/electromenager_dialog.dart';
import 'package:habitafrance/presentation/widgets/lot_dialog.dart';
import 'package:habitafrance/presentation/widgets/lot_search_field.dart';
import 'package:habitafrance/presentation/widgets/form_page_header.dart';
import 'package:habitafrance/presentation/widgets/number_stepper_field.dart';
import 'package:habitafrance/presentation/widgets/photo_picker_field.dart';
import 'package:habitafrance/presentation/widgets/unsaved_changes_dialog.dart';
import 'package:habitafrance/theme/card_delete_button.dart';
import 'package:habitafrance/utils/address_number.dart';
import 'package:habitafrance/utils/currency.dart';
import 'package:habitafrance/presentation/tour/guided_tours.dart';
import 'package:habitafrance/theme/app_accordion.dart';
import 'package:habitafrance/theme/app_breakpoints.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_spacing.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/utils/responsive_form_wrapper.dart';
import 'package:habitafrance/utils/user_message.dart';

// ── Règles du formulaire (pures, testées sans widget) ─────────────────────────

/// Plafond légal du dépôt de garantie, en mois : 2 en meublé, 1 en non meublé.
@visibleForTesting
int depotMaxMois(bool meuble) => meuble ? 2 : 1;

/// Dépôt de garantie proposé par défaut : **1 mois** (le minimum courant), pas
/// le plafond — un maximum pré-rempli se lit comme une recommandation.
@visibleForTesting
const String kDepotMoisParDefaut = '1';

/// Écrit un nombre de mois sans « .0 » parasite (`1.0` → `1`, `1.5` → `1.5`).
@visibleForTesting
String formatMois(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toString();

/// Message d'erreur du dépôt de garantie, ou `null` s'il est acceptable.
/// Vide = pas d'erreur (champ facultatif) ; [meuble] `null` = non choisi (le
/// champ est alors verrouillé, rien à valider).
@visibleForTesting
String? depotMoisError(String? raw, {required bool? meuble}) {
  if (meuble == null) return null;
  final text = (raw ?? '').trim().replaceAll(',', '.');
  if (text.isEmpty) return null;
  final v = double.tryParse(text);
  if (v == null || v < 0) return 'Dépôt de garantie invalide';
  final max = depotMaxMois(meuble);
  if (v > max) {
    // Texte COURT : le champ est étroit et l'erreur tient sur une ligne —
    // l'ancienne phrase était coupée (« …(location … »).
    return 'Maximum légal : $max mois (${meuble ? 'meublée' : 'non meublée'})';
  }
  return null;
}

/// Durée légale minimale du bail, en mois : 12 en meublé, 36 en nu.
/// Tant que « Location meublée ? » n'est pas choisi, la valeur de repli est 36
/// (le cas nu) — **mais elle n'est plus AFFICHÉE** avant le choix (voir
/// [dureeInitialeAffichee]) : un « 36 » proposé avant d'avoir répondu
/// laissait croire que le minimum était déjà réglé.
@visibleForTesting
int defaultDureeBailMois(bool? meuble) => meuble == true ? 12 : 36;

/// Valeur affichée dans « Durée du bail » à l'ouverture : **vide** tant que
/// « Location meublée ? » n'est pas choisi (et que l'immeuble n'a pas de durée
/// enregistrée) ; sinon la durée enregistrée, ou le minimum légal du choix.
@visibleForTesting
String dureeInitialeAffichee({int? enregistree, required bool? meuble}) {
  if (enregistree != null) return '$enregistree';
  return meuble == null ? '' : '${defaultDureeBailMois(meuble)}';
}

/// Texte d'aide sous « Durée du bail » : invite à choisir d'abord meublé ou
/// non tant que ce n'est pas fait, puis rappelle le minimum légal.
@visibleForTesting
String dureeHelperText(bool? meuble) => meuble == null
    ? "Choisissez d'abord meublé ou non"
    : 'Minimum légal : 12 mois (meublé) · 36 mois (non meublé)';

/// Durée **enregistrée** : la valeur saisie ; si elle est vide parce que
/// « Location meublée ? » n'a jamais été choisi, on retombe sur le repli
/// historique (36) — la règle de gravation n'a pas changé : meublé 12, nu 36.
@visibleForTesting
int? dureeBailAEnregistrer(String? raw, bool? meuble) =>
    int.tryParse((raw ?? '').trim()) ??
    (meuble == null ? defaultDureeBailMois(null) : null);

/// Texte de la durée après un changement de « Location meublée ? ».
///
/// La durée suit le minimum légal **tant que la personne ne l'a pas modifiée
/// à la main** : champ vide, ou égal au défaut de l'ancien choix → on prend le
/// défaut du nouveau (12 ↔ 36). Une valeur saisie (ex. 24) est conservée.
@visibleForTesting
String dureeAfterMeubleChange({
  required String? current,
  required bool? previousMeuble,
  required bool? newMeuble,
}) {
  final cur = (current ?? '').trim();
  if (cur.isEmpty || cur == '${defaultDureeBailMois(previousMeuble)}') {
    return '${defaultDureeBailMois(newMeuble)}';
  }
  return cur;
}

/// Code postal : facultatif, mais s'il est saisi il faut 5 chiffres (France).
@visibleForTesting
String? codePostalError(String? raw) {
  final v = (raw ?? '').trim();
  if (v.isEmpty) return null;
  if (!RegExp(r'^\d{5}$').hasMatch(v)) {
    return 'Code postal invalide (5 chiffres)';
  }
  return null;
}

/// Message affiché après l'enregistrement d'un immeuble. À la **création**, si
/// l'écran hôte sait ouvrir le formulaire de chambre ([hasNextStep]), on dit
/// quoi faire ensuite ; sinon (formulaire imbriqué dans « Nouvelle chambre »)
/// la phrase serait trompeuse et on reste sur la confirmation simple.
String immeubleSavedMessage({
  required bool isEditing,
  required bool hasNextStep,
}) {
  if (isEditing) return 'Immeuble modifié avec succès';
  return hasNextStep
      ? 'Immeuble créé. Ensuite : ajoutez une chambre.'
      : 'Immeuble créé avec succès';
}

class NouveauImmeublePage extends StatefulWidget {
  final ImmeublesModel? immeuble;
  final VoidCallback? onSaved;
  final VoidCallback? onBack;

  /// « Ajouter une chambre » : action du message affiché après la **création**
  /// d'un immeuble (prochaine étape logique). Null → le message n'a pas
  /// d'action (écrans qui ne savent pas ouvrir le formulaire de chambre).
  final void Function(int immeubleId)? onAjouterChambre;

  /// Démarre automatiquement le **tour guidé** à l'ouverture (lien du manuel
  /// `?tour=immeuble` ou bouton « Oui » de la boîte de dialogue d'accueil).
  final bool startTour;

  const NouveauImmeublePage({
    super.key,
    this.immeuble,
    this.onSaved,
    this.onBack,
    this.onAjouterChambre,
    this.startTour = false,
  });

  @override
  State<NouveauImmeublePage> createState() => _NouveauImmeublePageState();
}

class _NouveauImmeublePageState extends State<NouveauImmeublePage> {
  final _formKey = GlobalKey<FormBuilderState>();

  late Future<List<ImmeubleTypeModel>> _typesFuture;
  late Future<_Bundle> _bundleFuture;

  ImmeubleTypeModel? _selectedType;
  String _address = '';

  /// Texte du champ adresse au dernier changement, et celui d'**avant** : au
  /// choix d'une suggestion le champ est déjà passé au libellé BAN —
  /// `_addressPrevious` est alors ce que la personne avait tapé (numéro inclus).
  String _addressCurrent = '';
  String _addressPrevious = '';

  /// Valeur initiale + clé du champ adresse : recréé quand on complète le
  /// libellé BAN avec le numéro tapé (sinon il afficherait le libellé nu).
  String _addressInitial = '';
  Key _addressFieldKey = UniqueKey();

  /// Texte pour lequel [_latitude]/[_longitude] ont été obtenus (libellé BAN
  /// choisi, ou adresse enregistrée). Si le texte affiché s'en écarte (numéro
  /// ajouté à la main), les coordonnées sont périmées → re-géocodage au save.
  String? _geocodedAddress;

  /// Coordonnées géocodées de l'adresse — c'est ce qui place l'immeuble sur la
  /// carte de recherche. Renseignées au choix d'une suggestion, et sinon
  /// rattrapées à l'enregistrement par [_ensureLocationData].
  double? _latitude;
  double? _longitude;
  List<String> _photos = [];
  String? _mainPhoto;
  bool _isSubmitting = false;
  bool _isBailLocation = false;

  // Charges sélectionnées
  List<ChargeSelection> _charges = [];

  // Lots de copropriété : en création, vivent dans le brouillon (créés au
  // save) ; en édition, l'immeuble existe → persistés tout de suite.
  List<ImmeubleLotModel> _existingLots = [];
  // Catalogue complet des lots du propriétaire (pour la recherche).
  List<ImmeubleLotModel> _allLots = [];

  // Valeurs « live » de champs qui pilotent l'UI (réactivité).
  bool? _meuble; // location meublée ? (déverrouille le dépôt de garantie)

  /// Texte initial + clé du champ « Durée du bail » : re-clé quand « Location
  /// meublée ? » change et que la durée suit le défaut légal (12 ↔ 36).
  // Vide tant que « Location meublée ? » n'est pas choisi (voir
  // [dureeInitialeAffichee]).
  String _dureeInitial = '';
  int _dureeEpoch = 0;
  String? _dpe; // classe DPE sélectionnée (pour afficher la croix « effacer »)

  // Brouillon en mémoire (pièces communes + électroménager), persisté au save.
  // En création, les pièces que tout logement possède sont déjà cochées
  // (W4-10) ; en édition le brouillon de pièces n'est pas utilisé.
  late final ImmeubleDraft _draft = widget.immeuble == null
      ? ImmeubleDraft.avecPiecesParDefaut()
      : ImmeubleDraft();

  // Parties communes
  ImmeublesModel? _createdImmeuble;

  ImmeublesModel? get _persistedImmeuble => widget.immeuble ?? _createdImmeuble;
  bool get _isEditing => _persistedImmeuble != null;

  // ── Tour guidé ─────────────────────────────────────────────────────────────
  bool _tourActive = false;
  final _kHeader = GlobalKey();
  final _kType = GlobalKey();
  final _kAddress = GlobalKey();
  final _kBail = GlobalKey();
  final _kPhotos = GlobalKey();
  final _kCommunes = GlobalKey();

  @override
  void initState() {
    super.initState();
    _typesFuture = ReferenceDatasource.immeubleTypes();
    _bundleFuture = _loadBundle();
    _captureBaselineWhenReady();
    final imm = widget.immeuble;
    if (imm != null) {
      _address = imm.address ?? '';
      _addressInitial = _address;
      _addressCurrent = _address;
      _latitude = imm.latitude;
      _longitude = imm.longitude;
      if (imm.latitude != null && imm.longitude != null && _address.isNotEmpty) {
        _geocodedAddress = _address;
      }
      _photos = List.from(imm.commonPhotos);
      _mainPhoto = imm.mainPhoto;
      _isBailLocation = imm.bailLocation;
      _meuble = imm.locationMeuble;
      _dpe = imm.dpeClasse;
      _dureeInitial = dureeInitialeAffichee(
        enregistree: imm.dureeBailMois,
        meuble: _meuble,
      );
      _typesFuture.then((types) {
        if (!mounted) return;
        final match = types.where((t) => t.id == imm.typeId).firstOrNull;
        if (match != null) {
          setState(() => _selectedType = match);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _formKey.currentState?.fields['type']?.didChange(match);
          });
        }
      });
    }
    // Démarrage automatique du tour guidé (lien manuel / dialogue d'accueil).
    if (widget.startTour) {
      _tourActive = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Petit délai : laisse les FutureBuilder (types, charges) se rendre.
        Future.delayed(const Duration(milliseconds: 450), () {
          if (mounted) _startTour();
        });
      });
    }
  }

  // ── Tour guidé ─────────────────────────────────────────────────────────────

  /// Demande à l'utilisateur s'il veut suivre le tour guidé, puis le lance.
  Future<void> _askStartTour() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.school_outlined, color: AppColors.primary, size: 34),
        title: const Text('Tour guidé'),
        content: const Text(
          "Voulez-vous être guidé pas à pas pour créer votre premier immeuble ?\n\n"
          "Nous mettrons en surbrillance chaque étape. À la fin, vous pourrez "
          "conserver l'immeuble créé ou le supprimer.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non merci'),
          ),
          AppButton.primary(
            label: 'Oui, me guider',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true) {
      _tourActive = true;
      _startTour();
    }
  }

  void _startTour() {
    GuidedTour.show(context, [
      TourStep(
        key: _kType,
        title: "Type & nom",
        text:
            "Choisissez le type d'immeuble (appartement, maison…) et donnez-lui un nom reconnaissable.",
      ),
      TourStep(
        key: _kAddress,
        title: "Adresse",
        text:
            "Saisissez l'adresse : la ville, le département et la région se remplissent automatiquement.",
      ),
      TourStep(
        key: _kBail,
        title: "Type de bail",
        text:
            "« Location » = un seul contrat pour tout l'immeuble. « Bail individuel » = un contrat par chambre (colocation).",
      ),
      TourStep(
        key: _kPhotos,
        title: "Photos",
        text:
            "Ajoutez des photos des espaces communs. L'étoile définit la photo principale de l'annonce.",
      ),
      TourStep(
        key: _kCommunes,
        title: "Parties communes",
        text:
            "Cochez les pièces communes du logement : elles (et leur inventaire si la location est meublée) seront créées à l'enregistrement.",
      ),
      TourStep(
        key: _kHeader,
        title: "Enregistrer",
        text:
            "Quand tout est prêt, cliquez sur « Enregistrer » ici en haut pour créer l'immeuble.",
      ),
    ]);
  }

  /// Après une création **pendant le tour**, propose de conserver ou supprimer
  /// l'immeuble d'essai. Retourne true si on doit poursuivre la fermeture.
  Future<void> _askKeepOrDeleteAfterTour(int immeubleId) async {
    final choix = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          Icons.celebration_outlined,
          color: AppColors.primary,
          size: 34,
        ),
        title: const Text('Immeuble créé 🎉'),
        content: const Text(
          "Vous avez créé cet immeuble pendant le tour guidé.\n\n"
          "• « Conserver » : il restera dans votre liste comme un immeuble réel.\n"
          "• « Supprimer » : il sera effacé (ainsi que les pièces/inventaire créés pendant l'essai).\n\n"
          "Que souhaitez-vous faire ?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('Supprimer l\'essai'),
          ),
          AppButton.primary(
            label: 'Conserver',
            onPressed: () => Navigator.pop(ctx, 'keep'),
          ),
        ],
      ),
    );
    if (choix == 'delete') {
      try {
        await ImmeublesDatasource.delete(immeubleId);
        _snack('Immeuble d\'essai supprimé.');
      } catch (e) {
        _snack('Suppression impossible. ${userMessage(e)}');
      }
    }
  }

  Future<_Bundle> _loadBundle() async {
    final chargesRef = await ChargesReferenceDatasource.listAll(
      activeOnly: true,
    );
    List<ImmeubleChargeModel> existing = [];
    List<ImmeubleLotModel> existingLots = [];
    final imm = widget.immeuble;
    if (imm != null) {
      existing = await ImmeubleChargesDatasource.listByImmeuble(imm.id);
      existingLots = await ImmeubleLotsDatasource.listByImmeuble(imm.id);
    }
    final ownerId = AuthService.currentUser?.id;
    final allLots = ownerId == null
        ? <ImmeubleLotModel>[]
        : await ImmeubleLotsDatasource.listByOwner(ownerId);
    // Convertir en ChargeSelection initiales
    final initSel = existing
        .map((ic) {
          final ref = chargesRef
              .where((r) => r.id == ic.chargeRefId)
              .firstOrNull;
          if (ref == null) return null;
          return ChargeSelection(ref: ref, type: ic.type, montant: ic.montant);
        })
        .whereType<ChargeSelection>()
        .toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _charges = initSel;
        _existingLots = existingLots;
        _allLots = allLots;
      });
    });

    return _Bundle(chargesRef: chargesRef);
  }

  void _onAddressChanged(String text) {
    _address = text;
    if (text == _addressCurrent) return; // l'Autocomplete notifie parfois 2 fois
    _addressPrevious = _addressCurrent;
    _addressCurrent = text;
  }

  void _onAddressSuggested(AddressSuggestion s) {
    // La BAN n'a pas toujours le numéro (« Rue Saint-Pierre 14000 Caen ») :
    // on rend à l'adresse le numéro que la personne avait tapé.
    final merged = keepTypedHouseNumber(_addressPrevious, s.label);
    setState(() {
      _address = merged;
      _addressCurrent = merged;
      // Les coordonnées correspondent au libellé BAN ; si on y a ajouté un
      // numéro, elles sont au niveau de la rue → périmées → re-géocodage.
      _geocodedAddress = s.label;
      if (merged != s.label) {
        _addressInitial = merged;
        _addressFieldKey = UniqueKey();
      }
      // La BAN renvoie déjà le point : pas de second appel pour la carte.
      if (s.hasCoordinates) {
        _latitude = s.latitude;
        _longitude = s.longitude;
      }
    });
    _formKey.currentState?.fields['city']?.didChange(s.city);
    _formKey.currentState?.fields['department']?.didChange(s.department);
    _formKey.currentState?.fields['region']?.didChange(s.region);
    if (s.postcode.isNotEmpty) {
      _formKey.currentState?.fields['code_postal']?.didChange(s.postcode);
    }
  }

  Future<void> _ensureLocationData() async {
    final state = _formKey.currentState;
    if (state == null) return;
    final dept = (state.fields['department']?.value as String?)?.trim() ?? '';
    final region = (state.fields['region']?.value as String?)?.trim() ?? '';
    final cp = (state.fields['code_postal']?.value as String?)?.trim() ?? '';
    final address = _address.trim();
    if (address.isEmpty) return;
    // Les coordonnées comptent autant que le reste : sans elles l'immeuble
    // n'apparaît pas sur la carte de recherche. On relance donc le géocodage
    // tant qu'elles manquent, même si département/région/CP sont déjà remplis
    // (cas d'un immeuble saisi avant l'existence de la carte, que l'on rouvre)
    // — et aussi quand le numéro de voie a été ajouté/modifié à la main après
    // le choix de la suggestion (le point serait au niveau de la rue).
    final geoOk = _latitude != null && _longitude != null;
    final stale = addressCoordinatesStale(
      geocodedAddress: _geocodedAddress,
      currentAddress: address,
    );
    if (dept.isNotEmpty &&
        region.isNotEmpty &&
        cp.isNotEmpty &&
        geoOk &&
        !stale) {
      return;
    }
    final results = await AddressSearchService.search(address);
    if (results.isEmpty || !mounted) return;
    final s = results.first;
    if (dept.isEmpty && s.department.isNotEmpty) {
      state.fields['department']?.didChange(s.department);
    }
    if (region.isEmpty && s.region.isNotEmpty) {
      state.fields['region']?.didChange(s.region);
    }
    if ((state.fields['city']?.value as String?)?.trim().isEmpty != false &&
        s.city.isNotEmpty) {
      state.fields['city']?.didChange(s.city);
    }
    if (cp.isEmpty && s.postcode.isNotEmpty) {
      state.fields['code_postal']?.didChange(s.postcode);
    }
    if ((!geoOk || stale) && s.hasCoordinates) {
      _latitude = s.latitude;
      _longitude = s.longitude;
      _geocodedAddress = address;
    }
  }

  /// Instantané des valeurs une fois le formulaire chargé et normalisé
  /// (type, adresse, surface…) : référence de [_hasRealChanges].
  Map<String, Object?>? _baseline;

  Map<String, Object?> _currentValues() => {
    ...?_formKey.currentState?.instantValue,
    '__address': _address,
    '__photos': _photos,
    '__main_photo': _mainPhoto,
  };

  /// Prend l'instantané quand types et bundle sont chargés **et** que les
  /// `didChange` de chargement sont passés (deux frames).
  Future<void> _captureBaselineWhenReady() async {
    try {
      await Future.wait([_typesFuture, _bundleFuture]);
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      _baseline = Map.of(_currentValues());
    } catch (_) {
      // Chargement en échec : pas d'instantané → aucune alerte « non
      // sauvegardé » (rien n'a pu être édité sur un formulaire absent).
    }
  }

  /// Vrai seulement si une valeur diffère de l'instantané (et non dès qu'un
  /// champ a reçu un `didChange` — voir `immeuble_form_dirty.dart`).
  bool get _hasRealChanges {
    final base = _baseline;
    if (base == null) return false;
    return immeubleFormChanged(base, _currentValues());
  }

  Future<void> _handleBack() async {
    if (!_hasRealChanges) {
      widget.onBack?.call();
      return;
    }
    final choice = await showUnsavedChangesDialog(context);
    if (!mounted) return;
    switch (choice) {
      case UnsavedChoice.cancel:
        return;
      case UnsavedChoice.discard:
        widget.onBack?.call();
      case UnsavedChoice.save:
        await _submit();
    }
  }

  ImmeublesModel _buildModel(
    Map<String, dynamic> values,
    ImmeubleTypeModel type,
  ) {
    String? trimOrNull(String? v) =>
        v?.trim().isEmpty == true ? null : v?.trim();
    final meuble = values['location_meuble'] as bool?;
    return ImmeublesModel(
      id: _persistedImmeuble?.id ?? 0,
      name: values['name'] as String,
      ownerId: AuthService.currentUser?.id,
      typeId: type.id,
      address: _address.trim().isEmpty ? null : _address.trim(),
      city: trimOrNull(values['city'] as String?),
      region: trimOrNull(values['region'] as String?),
      department: trimOrNull(values['department'] as String?),
      codePostal: trimOrNull(values['code_postal'] as String?),
      latitude: _latitude,
      longitude: _longitude,
      totalM2: double.tryParse(
        ((values['total_m2'] as String?) ?? '').replaceAll(',', '.'),
      ),
      description: trimOrNull(values['description'] as String?),
      commonPhotos: _photos,
      isActive: !((values['desactiver'] as bool?) ?? false),
      mainPhoto: _mainPhoto,
      bailLocation: (values['bail_location'] as bool?) ?? false,
      bailIndividuel: (values['bail_individuel'] as bool?) ?? false,
      prixLoyer: _isBailLocation
          ? double.tryParse(
              ((values['prix_loyer'] as String?) ?? '').replaceAll(',', '.'),
            )
          : null,
      locationMeuble: meuble,
      depotGarantieMois: double.tryParse(
        ((values['depot_garantie_mois'] as String?) ?? '').replaceAll(',', '.'),
      ),
      dpeClasse: trimOrNull(values['dpe_classe'] as String?),
      irlReference: trimOrNull(values['irl_reference'] as String?),
      dureeBailMois: dureeBailAEnregistrer(
        values['duree_bail_mois'] as String?,
        meuble,
      ),
    );
  }

  Future<void> _saveCharges(int immeubleId) async {
    // Supprimer les charges existantes puis insérer les nouvelles.
    await ImmeubleChargesDatasource.deleteByImmeuble(immeubleId);
    for (final sel in _charges) {
      await ImmeubleChargesDatasource.upsert(
        ImmeubleChargeModel(
          id: 0,
          immeubleId: immeubleId,
          chargeRefId: sel.ref.id,
          type: sel.type,
          montant: sel.montant,
        ),
      );
    }
  }

  /// Persiste le brouillon (pièces communes sélectionnées + leur inventaire,
  /// puis l'électroménager au niveau immeuble) après création de l'immeuble.
  Future<void> _persistDraft(int immeubleId) async {
    if (_draft.pieces.isNotEmpty) {
      await CommonsSeeder.seedSelection(
        immeubleId,
        meuble: _meuble ?? false,
        minimal: _draft.inventaireAllege,
        selection: [
          for (final p in _draft.pieces) (nom: p.nom, quantite: p.quantite),
        ],
      );
    }
    if (_draft.electromenager.isNotEmpty) {
      await InventaireDatasource.createMany([
        for (final a in _draft.electromenager) _articleToModel(a, immeubleId),
      ]);
    }
    for (final l in _draft.lots) {
      await ImmeubleLotsDatasource.assignToImmeuble(l.id, immeubleId);
    }
  }

  /// « Location meublée ? » change : le dépôt repart de son défaut (1) et la
  /// durée suit le minimum légal (12 meublé / 36 nu) **si elle n'a pas été
  /// modifiée à la main**. Les deux steppers sont re-clés pour afficher la
  /// nouvelle valeur ; `FormBuilder` garde pourtant l'ancienne valeur d'un champ
  /// de même nom ré-enregistré → on la réaligne à la frame suivante.
  void _onMeubleChanged(bool? v) {
    final previous = _meuble;
    final dureeField = _formKey.currentState?.fields['duree_bail_mois'];
    final nextDuree = dureeAfterMeubleChange(
      current: dureeField?.value as String?,
      previousMeuble: previous,
      newMeuble: v,
    );
    final saved = widget.immeuble?.depotGarantieMois;
    final depotText = (saved != null && v == widget.immeuble?.locationMeuble)
        ? formatMois(saved)
        : kDepotMoisParDefaut;
    setState(() {
      _meuble = v;
      if (nextDuree != (dureeField?.value as String? ?? '')) {
        _dureeInitial = nextDuree;
        _dureeEpoch++;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fields = _formKey.currentState?.fields;
      fields?['duree_bail_mois']?.didChange(nextDuree);
      if (v != null) fields?['depot_garantie_mois']?.didChange(depotText);
    });
  }

  /// Signale (en rouge, sous le champ) un dépôt de garantie au-dessus du
  /// plafond légal. `NumberStepperField` n'expose pas de `validator` : l'erreur
  /// passe par `invalidate()`, que `didChange` efface dès la frappe suivante et
  /// qui bloque `saveAndValidate` tant qu'elle est là.
  bool _flagDepotError({bool focus = true}) {
    final field = _formKey.currentState?.fields['depot_garantie_mois'];
    if (field == null) return false;
    final err = depotMoisError(field.value as String?, meuble: _meuble);
    if (err == null) return false;
    field.invalidate(err, shouldFocus: focus);
    return true;
  }

  Future<void> _submit() async {
    // Dépôt au-dessus du plafond légal : erreur visible, pas d'enregistrement.
    if (_flagDepotError()) return;
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;
    final values = _formKey.currentState!.value;
    final type = values['type'] as ImmeubleTypeModel?;
    if (type == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Sélectionnez un type d'immeuble")),
      );
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      await _ensureLocationData();
      // `value` est l'instantané pris par `saveAndValidate` AVANT le géocodage :
      // on re-sauvegarde pour que ville/département/région/CP complétés par la
      // BAN arrivent bien dans le modèle.
      _formKey.currentState!.save();
      final model = _buildModel(_formKey.currentState!.value, type);
      ImmeublesModel saved;
      if (_isEditing) {
        await ImmeublesDatasource.update(model);
        saved = model;
      } else {
        saved = await ImmeublesDatasource.create(model);
      }
      await _saveCharges(saved.id);
      // À la création : matérialiser le brouillon (pièces communes + inventaire
      // + électroménager) et le rattacher à l'immeuble.
      if (widget.immeuble == null) {
        await _persistDraft(saved.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            immeubleSavedMessage(
              isEditing: _isEditing,
              hasNextStep: widget.onAjouterChambre != null,
            ),
          ),
          duration: snackDuration(
            hasAction: !_isEditing && widget.onAjouterChambre != null,
            base: _isEditing
                ? const Duration(seconds: 4)
                : const Duration(seconds: 8),
          ),
          action: (!_isEditing && widget.onAjouterChambre != null)
              ? SnackBarAction(
                  label: 'Ajouter une chambre',
                  // L'immeuble qui vient d'être créé arrive pré-sélectionné.
                  onPressed: () => widget.onAjouterChambre!(saved.id),
                )
              : null,
        ),
      );
      // Création pendant le tour guidé → proposer de conserver ou supprimer.
      if (_tourActive && widget.immeuble == null) {
        await _askKeepOrDeleteAfterTour(saved.id);
        _tourActive = false;
      }
      widget.onSaved?.call();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userMessage(e))));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── Parties communes (sélection en brouillon) ─────────────────────────────

  // En création, les électroménagers vivent dans le brouillon (créés au save) ;
  // en édition, l'immeuble existe → on les crée tout de suite dans son
  // inventaire et on les affiche dans la liste de session.
  final List<ArticleDraft> _electroAddedInEdit = [];

  InventaireModel _articleToModel(ArticleDraft a, int immeubleId) =>
      InventaireModel(
        id: 0,
        immeubleId: immeubleId,
        meubleRefId: a.ref?.id,
        nomCustom: a.ref == null ? a.nomCustom : null,
        valeur: a.valeur,
        quantite: a.quantite,
        description: a.description,
        photos: a.photos,
        createdAt: DateTime.now(),
        valeurAchat: a.valeurAchat,
        dateAcquisition: a.dateAcquisition,
        categorieVetusteCustom: a.categorieVetuste,
      );

  Future<void> _ajouterElectromenager() async {
    final article = await showElectromenagerDialog(
      context,
      // « Ajouter et continuer » : l'article est pris en compte tout de suite,
      // le pop-up reste ouvert (il affiche lui-même « Article ajouté »). Une
      // erreur remonte au pop-up, qui ne vide alors pas le formulaire.
      onAjouterEtContinuer: (a) => _enregistrerElectromenager(a),
    );
    if (article == null || !mounted) return;
    try {
      await _enregistrerElectromenager(article);
      if (mounted && _persistedImmeuble != null) {
        _snack('Électroménager ajouté à l\'inventaire.');
      }
    } catch (e) {
      if (mounted) _snack(userMessage(e));
    }
  }

  /// Prend en compte un électroménager : en édition, écrit tout de suite dans
  /// l'inventaire de l'immeuble ; en création, l'ajoute au brouillon.
  Future<void> _enregistrerElectromenager(ArticleDraft article) async {
    final imm = _persistedImmeuble;
    if (imm != null) {
      await InventaireDatasource.createMany([_articleToModel(article, imm.id)]);
      if (!mounted) return;
      setState(() => _electroAddedInEdit.add(article));
    } else {
      setState(() => _draft.electromenager.add(article));
    }
  }

  // ── Lots de copropriété ───────────────────────────────────────────────────
  // Les lots sont un catalogue indépendant (page « Lots ») : on les
  // recherche/sélectionne ici, ou on en crée un nouveau à la volée. En
  // création d'immeuble, la sélection reste en brouillon (rattachée au save) ;
  // en édition, le rattachement (`assignToImmeuble`) est immédiat.

  Future<void> _ajouterLot() async {
    final ownerId = AuthService.currentUser?.id;
    if (ownerId == null) return;
    final imm = _persistedImmeuble;
    final created = await showLotDialog(
      context,
      ownerId: ownerId,
      immeubleId: imm?.id,
    );
    if (created == null || !mounted) return;
    setState(() {
      _allLots = [..._allLots, created];
      if (imm != null) {
        _existingLots = [..._existingLots, created];
      } else {
        _draft.lots.add(created);
      }
    });
  }

  Future<void> _selectionnerLot(ImmeubleLotModel lot) async {
    final imm = _persistedImmeuble;
    if (imm != null) {
      try {
        await ImmeubleLotsDatasource.assignToImmeuble(lot.id, imm.id);
        if (!mounted) return;
        setState(() => _existingLots = [..._existingLots, lot]);
        _snack('Lot rattaché.');
      } catch (e) {
        if (mounted) _snack(userMessage(e));
      }
    } else {
      setState(() => _draft.lots.add(lot));
    }
  }

  Future<void> _retirerLot(ImmeubleLotModel lot) async {
    final imm = _persistedImmeuble;
    if (imm != null) {
      try {
        await ImmeubleLotsDatasource.unassignFromImmeuble(lot.id);
        if (!mounted) return;
        setState(
          () => _existingLots = _existingLots
              .where((l) => l.id != lot.id)
              .toList(),
        );
      } catch (e) {
        if (mounted) _snack(userMessage(e));
      }
    } else {
      setState(() => _draft.lots.removeWhere((l) => l.id == lot.id));
    }
  }

  // ── Sections « brouillon » (création seulement) ──────────────────────────

  /// En édition, les pièces/inventaire existent déjà : on renvoie une note qui
  /// renvoie vers la fiche de l'immeuble plutôt que de risquer un doublon.
  Widget _editNote(String texte) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.info_outline, size: 16, color: AppColors.onSurfaceVariant),
      const SizedBox(width: AppSpacing.xs),
      Expanded(
        child: Text(
          texte,
          style: AppTypography.labelSm.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );

  Widget _partiesCommunesBody() {
    if (widget.immeuble != null) {
      return _editNote(
        'Les pièces communes se gèrent dans la fiche de l\'immeuble.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Les pièces courantes sont déjà cochées : décochez celles que le '
          'logement n\'a pas. '
          'Indiquez une quantité pour en créer plusieurs (ex. 2 WC).',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Pas de bouton « Ajouter » : la sélection est déjà le brouillon,
        // matérialisé par « Enregistrer » (`_persistDraft`). Le sélecteur dit
        // lui-même, en bas, ce qui sera créé (pièces + inventaire si meublé) :
        // une seconde phrase quasi identique ici était redondante. La clé
        // `_kCommunes` (cible du tour guidé) est donc posée sur le sélecteur.
        KeyedSubtree(
          key: _kCommunes,
          child: PiecesCommunesSelector(
            draft: _draft,
            meuble: _meuble,
            onChanged: () => setState(() {}),
          ),
        ),
      ],
    );
  }

  Widget _electromenagerBody() {
    final editing = widget.immeuble != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          editing
              ? "Ajoutez un électroménager : il sera rattaché à l'inventaire "
                    'de cet immeuble.'
              : 'Ajoutez les électroménagers : ils seront rattachés à cet immeuble.',
          style: AppTypography.bodyMd.copyWith(
            color: AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Création : liste du brouillon ; édition : ajoutés dans cette session.
        if (!editing && _draft.electromenager.isNotEmpty) ...[
          _electroTableHeader(),
          ..._draft.electromenager.asMap().entries.map((e) {
            final a = e.value;
            return _electroTableRow(
              nom: a.displayNom,
              categorie: a.ref?.categorie ?? '—',
              quantite: a.quantite,
              valeur: a.valeur,
              onDelete: () =>
                  setState(() => _draft.electromenager.removeAt(e.key)),
            );
          }),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (editing && _electroAddedInEdit.isNotEmpty) ...[
          _electroTableHeader(),
          ..._electroAddedInEdit.map(
            (a) => _electroTableRow(
              nom: a.displayNom,
              categorie: a.ref?.categorie ?? '—',
              quantite: a.quantite,
              valeur: a.valeur,
              onDelete: null,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Gérez tout l\'inventaire (modifier/supprimer) depuis l\'onglet '
            'Inventaire de l\'immeuble.',
            style: AppTypography.labelSm.copyWith(
              color: AppColors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton.primary(
            icon: Icons.add,
            label: 'Ajouter un électroménager',
            onPressed: _ajouterElectromenager,
          ),
        ),
      ],
    );
  }

  // Table d'électroménager : Nom · Catégorie · Qté · (€) · suppression.
  // Sous AppBreakpoints.compact, les 4 colonnes en flex fixe deviennent trop
  // étroites/illisibles : on bascule sur une carte empilée (comme le fait déjà
  // le tableau de l'Inventaire en dessous de son propre seuil).
  static const _electroFlex = [4, 3, 2, 3];

  Widget _electroTableHeader() => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < AppBreakpoints.compact) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                flex: _electroFlex[i],
                child: Text(
                  const ['NOM', 'CATÉGORIE', 'QTÉ', 'VALEUR'][i],
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(width: 40),
          ],
        ),
      );
    },
  );

  Widget _electroTableRow({
    required String nom,
    required String categorie,
    required int quantite,
    required double? valeur,
    required VoidCallback? onDelete,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final deleteButton = onDelete == null
          ? null
          : CardDeleteButton(onPressed: onDelete);
      if (constraints.maxWidth < AppBreakpoints.compact) {
        return Card(
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nom, overflow: TextOverflow.ellipsis),
                      Text(
                        categorie,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Qté $quantite'
                        '${valeur != null ? ' · ${formatEuros(valeur)}' : ''}',
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ?deleteButton,
              ],
            ),
          ),
        );
      }
      return Card(
        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                flex: _electroFlex[0],
                child: Text(nom, overflow: TextOverflow.ellipsis),
              ),
              Expanded(
                flex: _electroFlex[1],
                child: Text(
                  categorie,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMd.copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(flex: _electroFlex[2], child: Text('$quantite')),
              Expanded(
                flex: _electroFlex[3],
                child: Text(valeur != null ? formatEuros(valeur) : '—'),
              ),
              SizedBox(width: 40, child: deleteButton),
            ],
          ),
        ),
      );
    },
  );

  Widget _chargesAccordion(_Bundle? bundle) {
    final Widget body;
    if (bundle == null) {
      body = const LinearProgressIndicator();
    } else if (bundle.chargesRef.isEmpty) {
      body = Text(
        'Aucune charge disponible. Contactez le super admin.',
        style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
      );
    } else {
      body = ChargesSelector(
        available: bundle.chargesRef,
        initial: _charges,
        onChanged: (sel) => setState(() => _charges = sel),
      );
    }
    return AppAccordion(
      icon: Icons.receipt_long_outlined,
      title: 'Charges locatives',
      subtitle: widget.immeuble?.bailIndividuel == true
          ? 'Copiées automatiquement dans chaque nouvelle chambre.'
          : 'Définissez les charges pour ce bien.',
      children: [body],
    );
  }

  Widget _lotsAccordion() {
    final editing = _isEditing;
    final selected = editing ? _existingLots : _draft.lots;
    final selectedIds = selected.map((l) => l.id).toSet();
    return AppAccordion(
      icon: Icons.apartment_outlined,
      title: 'Lots de copropriété',
      subtitle: 'Recherchez un lot déjà créé, ou ajoutez-en un nouveau.',
      children: [
        LotSearchField(
          lots: _allLots,
          selectedIds: selectedIds,
          onSelect: _selectionnerLot,
          onCreateNew: _ajouterLot,
        ),
        if (selected.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: selected
                .map(
                  (l) => Chip(
                    label: Text(l.displayLabel),
                    onDeleted: () => _retirerLot(l),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }

  // ── Helpers de mise en page ───────────────────────────────────────────────

  Widget _twoColumns(
    Widget left,
    Widget right, {
    bool wide = true,
    int flexLeft = 1,
    int flexRight = 1,
  }) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: AppSpacing.md),
          right,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(flex: flexLeft, child: left),
        const SizedBox(width: AppSpacing.md),
        Flexible(flex: flexRight, child: right),
      ],
    );
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(text, style: AppTypography.labelMd),
  );

  /// Dépôt de garantie : verrouillé tant que « Location meublée ? » n'est pas
  /// choisi ; sinon champ éditable avec le plafond légal correspondant.
  Widget _depotField() {
    if (_meuble == null) {
      return TextField(
        enabled: false,
        decoration: const InputDecoration(
          labelText: 'Dépôt de garantie (mois)',
          helperText: 'Sélectionnez d\'abord « Location meublée ? »',
          prefixIcon: Icon(Icons.lock_outline),
        ),
      );
    }
    // Plafond légal selon le type de location (meublé = 2, non meublé = 1).
    final maxMois = depotMaxMois(_meuble == true);
    // Valeur enregistrée conservée seulement tant que le choix meublé/non
    // meublé est celui de l'enregistrement (sinon 2 mois « hérités » d'un
    // meublé deviendraient aussitôt invalides en non meublé).
    final saved = widget.immeuble?.depotGarantieMois;
    final keepSaved = saved != null && _meuble == widget.immeuble?.locationMeuble;
    return NumberStepperField(
      // La clé force la reconstruction (et donc la valeur initiale) au passage
      // verrouillé → déverrouillé et au changement meublé/non-meublé.
      key: ValueKey('depot_$_meuble'),
      name: 'depot_garantie_mois',
      // Par défaut 1 mois (pas le plafond).
      initialValue: keepSaved ? formatMois(saved) : kDepotMoisParDefaut,
      labelText: 'Dépôt de garantie (mois)',
      helperText: _meuble == true
          ? 'Max légal : 2 mois (meublé)'
          : 'Max légal : 1 mois (non meublé)',
      prefixIcon: Icons.lock_open_outlined,
      min: 0,
      max: maxMois.toDouble(),
      // Saisie directe au-dessus du plafond : message rouge immédiat. (Le
      // `didChange` du stepper efface l'erreur précédente avant ce rappel.)
      onValue: (_) => _flagDepotError(focus: false),
    );
  }

  /// Champ Classe DPE avec une croix pour vider la valeur (DPE inconnu).
  Widget _dpeField() => FormBuilderDropdown<String>(
    name: 'dpe_classe',
    initialValue: widget.immeuble?.dpeClasse,
    decoration: InputDecoration(
      labelText: 'Classe DPE',
      helperText: 'Diagnostic de Performance Énergétique',
      prefixIcon: const Icon(Icons.eco_outlined),
      suffixIcon: _dpe != null
          ? IconButton(
              icon: const Icon(Icons.close, size: 18),
              tooltip: 'Effacer (DPE inconnu)',
              onPressed: () {
                _formKey.currentState?.fields['dpe_classe']?.didChange(null);
                setState(() => _dpe = null);
              },
            )
          : null,
    ),
    onChanged: (v) => setState(() => _dpe = v),
    items: ['A', 'B', 'C', 'D', 'E', 'F', 'G']
        .map(
          (c) => DropdownMenuItem(
            value: c,
            child: Row(
              children: [
                _DpeChip(classe: c),
                const SizedBox(width: AppSpacing.sm),
                Text(c),
              ],
            ),
          ),
        )
        .toList(),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _kHeader,
          child: FormPageHeader(
            title: _isEditing ? "Modifier l'immeuble" : "Nouvel immeuble",
            trailing: FormHeaderActions(
              onSave: _submit,
              onClose: _handleBack,
              isSaving: _isSubmitting,
              saveLabel: _isEditing
                  ? 'Enregistrer les modifications'
                  : 'Enregistrer',
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: ResponsiveFormWrapper(
              maxWidth: 860,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: FormBuilder(
                  key: _formKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 560;
                      return FutureBuilder<_Bundle>(
                        future: _bundleFuture,
                        builder: (ctx, snap) {
                          final bundle = snap.data;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Accès au tour guidé (aide pas à pas).
                              if (!_isEditing)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    onPressed: _askStartTour,
                                    icon: const Icon(
                                      Icons.school_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Faire tour guidé'),
                                  ),
                                ),
                              if (!_isEditing)
                                const SizedBox(height: AppSpacing.md),

                              // ══ 1 — Identification ══════════════════════
                              _sectionLabel("Identification"),
                              KeyedSubtree(
                                key: _kType,
                                child: _twoColumns(
                                  wide: wide,
                                  flexLeft: 1,
                                  flexRight: 2,
                                  FutureBuilder<List<ImmeubleTypeModel>>(
                                    future: _typesFuture,
                                    builder: (context, snapshot) {
                                      final items = snapshot.data ?? [];
                                      return FormBuilderDropdown<
                                        ImmeubleTypeModel
                                      >(
                                        key: ValueKey(_selectedType?.id),
                                        name: 'type',
                                        initialValue: _selectedType,
                                        decoration: const InputDecoration(
                                          labelText: "Type d'immeuble",
                                        ),
                                        items: items
                                            .map(
                                              (t) => DropdownMenuItem(
                                                value: t,
                                                child: Text(t.typeName),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (v) =>
                                            setState(() => _selectedType = v),
                                      );
                                    },
                                  ),
                                  FormBuilderTextField(
                                    name: 'name',
                                    initialValue: widget.immeuble?.name,
                                    decoration: const InputDecoration(
                                      labelText: 'Nom',
                                    ),
                                    validator: FormBuilderValidators.required(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 2 — Localisation ════════════════════════
                              _sectionLabel("Localisation"),
                              KeyedSubtree(
                                key: _kAddress,
                                child: AddressAutocompleteField(
                                  key: _addressFieldKey,
                                  initialValue: _addressInitial,
                                  onChanged: _onAddressChanged,
                                  onSuggestionSelected: _onAddressSuggested,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _twoColumns(
                                wide: wide,
                                FormBuilderTextField(
                                  name: 'code_postal',
                                  initialValue: widget.immeuble?.codePostal,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(5),
                                  ],
                                  autovalidateMode:
                                      AutovalidateMode.onUserInteraction,
                                  validator: codePostalError,
                                  decoration: const InputDecoration(
                                    labelText: 'Code postal',
                                    helperText: 'Rempli par l\'adresse (modifiable)',
                                  ),
                                ),
                                FormBuilderTextField(
                                  name: 'city',
                                  initialValue: widget.immeuble?.city,
                                  decoration: const InputDecoration(
                                    labelText: 'Ville',
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _twoColumns(
                                wide: wide,
                                FormBuilderTextField(
                                  name: 'department',
                                  initialValue: widget.immeuble?.department,
                                  decoration: const InputDecoration(
                                    labelText: 'Département',
                                  ),
                                ),
                                FormBuilderTextField(
                                  name: 'region',
                                  initialValue: widget.immeuble?.region,
                                  decoration: const InputDecoration(
                                    labelText: 'Région',
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 3 — Caractéristiques ════════════════════
                              _sectionLabel("Caractéristiques"),
                              wide
                                  ? Row(
                                      children: [
                                        Expanded(
                                          child: FormBuilderTextField(
                                            name: 'total_m2',
                                            initialValue: widget
                                                .immeuble
                                                ?.totalM2
                                                ?.toStringAsFixed(2),
                                            decoration: const InputDecoration(
                                              labelText: 'Surface totale (m²)',
                                            ),
                                            keyboardType:
                                                const TextInputType.numberWithOptions(
                                                  decimal: true,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.md),
                                        const Expanded(child: SizedBox()),
                                      ],
                                    )
                                  : FormBuilderTextField(
                                      name: 'total_m2',
                                      initialValue: widget.immeuble?.totalM2
                                          ?.toStringAsFixed(2),
                                      decoration: const InputDecoration(
                                        labelText: 'Surface totale (m²)',
                                      ),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                    ),
                              const SizedBox(height: AppSpacing.md),
                              FormBuilderTextField(
                                name: 'description',
                                initialValue: widget.immeuble?.description,
                                decoration: const InputDecoration(
                                  labelText: 'Description',
                                  alignLabelWithHint: true,
                                ),
                                maxLines: 4,
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 4 — Photos ══════════════════════════════
                              _sectionLabel("Photos des espaces communs"),
                              KeyedSubtree(
                                key: _kPhotos,
                                child: PhotoPickerField(
                                  folder: 'immeubles',
                                  initialPhotos: _photos,
                                  initialMainPhoto: _mainPhoto,
                                  onChanged: (urls) =>
                                      setState(() => _photos = urls),
                                  onMainPhotoChanged: (url) =>
                                      setState(() => _mainPhoto = url),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 5 — Type de bail ════════════════════════
                              _sectionLabel("Type de bail"),
                              KeyedSubtree(
                                key: _kBail,
                                child: _twoColumns(
                                  wide: wide,
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 360,
                                    ),
                                    child: FormBuilderCheckbox(
                                      name: 'bail_location',
                                      initialValue:
                                          widget.immeuble?.bailLocation ??
                                          false,
                                      title: const Text('Location'),
                                      subtitle: const Text(
                                        'Un seul contrat pour toutes les chambres de l\'immeuble.',
                                      ),
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      onChanged: (v) {
                                        setState(
                                          () => _isBailLocation = v ?? false,
                                        );
                                        if (v == true) {
                                          _formKey
                                              .currentState
                                              ?.fields['bail_individuel']
                                              ?.didChange(false);
                                        }
                                      },
                                    ),
                                  ),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 360,
                                    ),
                                    child: FormBuilderCheckbox(
                                      name: 'bail_individuel',
                                      initialValue:
                                          widget.immeuble?.bailIndividuel ??
                                          false,
                                      title: const Text(
                                        'Bail individuel (Colocation)',
                                      ),
                                      subtitle: const Text(
                                        'Contrat séparé pour chaque chambre.',
                                      ),
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      onChanged: (v) {
                                        if (v == true) {
                                          setState(
                                            () => _isBailLocation = false,
                                          );
                                          _formKey
                                              .currentState
                                              ?.fields['bail_location']
                                              ?.didChange(false);
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              if (_isBailLocation) ...[
                                const SizedBox(height: AppSpacing.md),
                                wide
                                    ? Row(
                                        children: [
                                          Expanded(
                                            child: FormBuilderTextField(
                                              name: 'prix_loyer',
                                              initialValue: widget
                                                  .immeuble
                                                  ?.prixLoyer
                                                  ?.toStringAsFixed(2),
                                              decoration: const InputDecoration(
                                                labelText:
                                                    'Valeur du loyer (€/mois)',
                                                prefixText: '€ ',
                                              ),
                                              keyboardType:
                                                  const TextInputType.numberWithOptions(
                                                    decimal: true,
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(width: AppSpacing.md),
                                          const Expanded(child: SizedBox()),
                                        ],
                                      )
                                    : FormBuilderTextField(
                                        name: 'prix_loyer',
                                        initialValue: widget.immeuble?.prixLoyer
                                            ?.toStringAsFixed(2),
                                        decoration: const InputDecoration(
                                          labelText: 'Valeur du loyer (€/mois)',
                                          prefixText: '€ ',
                                        ),
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                      ),
                              ],
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 6 — Informations contractuelles ═════════
                              _sectionLabel("Informations contractuelles"),
                              _twoColumns(
                                wide: wide,
                                FormBuilderDropdown<bool>(
                                  name: 'location_meuble',
                                  initialValue: _meuble,
                                  decoration: const InputDecoration(
                                    labelText: 'Location meublée ?',
                                    prefixIcon: Icon(Icons.chair_outlined),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: true,
                                      child: Text('Oui'),
                                    ),
                                    DropdownMenuItem(
                                      value: false,
                                      child: Text('Non'),
                                    ),
                                  ],
                                  onChanged: _onMeubleChanged,
                                ),
                                const SizedBox.shrink(),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _twoColumns(
                                wide: wide,
                                _depotField(),
                                NumberStepperField(
                                  key: ValueKey('duree_$_dureeEpoch'),
                                  name: 'duree_bail_mois',
                                  initialValue: _dureeInitial,
                                  labelText: 'Durée du bail (mois)',
                                  helperText: dureeHelperText(_meuble),
                                  prefixIcon: Icons.calendar_month_outlined,
                                  min: 1,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _twoColumns(
                                wide: wide,
                                _dpeField(),
                                FormBuilderTextField(
                                  name: 'irl_reference',
                                  initialValue: widget.immeuble?.irlReference,
                                  decoration: const InputDecoration(
                                    labelText: 'Référence IRL',
                                    helperText: 'Ex. : T2 2025 — 145,56',
                                    prefixIcon: Icon(
                                      Icons.trending_up_outlined,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 7 — Parties communes ════════════════════
                              _sectionLabel("Parties communes"),
                              _partiesCommunesBody(),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 7b — Électroménager ═════════════════════
                              _sectionLabel("Électroménager"),
                              _electromenagerBody(),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 8 — Charges locatives ═══════════════════
                              _chargesAccordion(bundle),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.md),

                              // ══ 8b — Lots de copropriété ═════════════════
                              _lotsAccordion(),
                              const SizedBox(height: AppSpacing.lg),
                              const Divider(),
                              const SizedBox(height: AppSpacing.sm),

                              // ══ 9 — Statut ══════════════════════════════
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 480,
                                ),
                                child: FormBuilderCheckbox(
                                  name: 'desactiver',
                                  initialValue:
                                      !(widget.immeuble?.isActive ?? true),
                                  title: const Text('Désactiver immeuble'),
                                  subtitle: const Text(
                                    'Le Immeuble et toutes les chambres seront masquées du site public.',
                                  ),
                                  activeColor: AppColors.error,
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xl),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Bundle {
  final List<ChargeReferenceModel> chargesRef;
  _Bundle({required this.chargesRef});
}

/// Chip coloré selon la classe DPE (A=vert foncé → G=rouge foncé).
class _DpeChip extends StatelessWidget {
  final String classe;
  const _DpeChip({required this.classe});

  static const _colors = {
    'A': Color(0xFF1A7A3A),
    'B': Color(0xFF4CAF50),
    'C': Color(0xFFA5C727),
    'D': Color(0xFFF9C74F),
    'E': Color(0xFFF4A261),
    'F': Color(0xFFE76F51),
    'G': Color(0xFFAB2328),
  };

  @override
  Widget build(BuildContext context) {
    // Ces couleurs sont celles de l'échelle DPE officielle : elles ne suivent
    // pas le thème (on ne « décore » pas un repère réglementaire). En revanche
    // la LETTRE doit rester lisible dessus : en blanc fixe, le « D » sur jaune
    // #F9C74F tombait à ~1.6:1. On choisit donc noir ou blanc selon la
    // luminance de la pastille.
    final color = _colors[classe] ?? Colors.grey;
    final onColor =
        color.computeLuminance() > 0.45 ? Colors.black : Colors.white;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        classe,
        style: TextStyle(
          color: onColor,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
