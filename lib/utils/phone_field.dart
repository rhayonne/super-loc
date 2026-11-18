import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart' as pnp;

/// Indicatif téléphonique proposé dans le sélecteur de [PhoneField].
///
/// Implementação própria (sem `form_builder_phone_field`, que prendia o
/// projeto em `flutter_form_builder ^10` — ver docs/infra/FLUTTER_UPGRADE.md,
/// « Fase 1 — material_ui »).
@immutable
class PhoneCountry {
  const PhoneCountry(
    this.iso,
    this.name,
    this.dial, {
    this.trunkZero = true,
  });

  /// Code ISO 3166-1 alpha-2 (affiché dans le sélecteur).
  final String iso;

  /// Nom du pays (français), affiché dans le menu.
  final String name;

  /// Indicatif international, avec le « + » (ex. `+33`).
  final String dial;

  /// `true` si le format national commence par un « 0 » de préfixe interurbain
  /// qui disparaît au format international (FR : 06… → +33 6…). `false` pour
  /// les plans où le 0 fait partie du numéro (Italie) ou n'existe pas.
  final bool trunkZero;
}

/// Pays proposés, dans l'ordre d'affichage. Les 4 premiers reprennent la
/// « priorityList » de l'ancien champ (FR, BE, CH, LU). Un indicatif absent de
/// la liste reste saisissable : il suffit de taper le numéro complet avec « + ».
const List<PhoneCountry> kPhoneCountries = [
  PhoneCountry('FR', 'France', '+33'),
  PhoneCountry('BE', 'Belgique', '+32'),
  PhoneCountry('CH', 'Suisse', '+41'),
  PhoneCountry('LU', 'Luxembourg', '+352', trunkZero: false),
  PhoneCountry('MC', 'Monaco', '+377', trunkZero: false),
  PhoneCountry('DE', 'Allemagne', '+49'),
  PhoneCountry('ES', 'Espagne', '+34', trunkZero: false),
  PhoneCountry('IT', 'Italie', '+39', trunkZero: false),
  PhoneCountry('PT', 'Portugal', '+351', trunkZero: false),
  PhoneCountry('NL', 'Pays-Bas', '+31'),
  PhoneCountry('GB', 'Royaume-Uni', '+44'),
  PhoneCountry('MA', 'Maroc', '+212'),
  PhoneCountry('DZ', 'Algérie', '+213'),
  PhoneCountry('TN', 'Tunisie', '+216', trunkZero: false),
  PhoneCountry('SN', 'Sénégal', '+221', trunkZero: false),
  PhoneCountry('US', 'États-Unis / Canada', '+1', trunkZero: false),
];

const PhoneCountry _kDefaultCountry = PhoneCountry('FR', 'France', '+33');

/// Champ téléphone international pour `FormBuilder`.
///
/// **Valeur du champ = numéro international complet, sans séparateurs**
/// (ex. `+33612345678`), ou `null` si vide. Elle est lisible sans `save()` via
/// [fullNumberFromState] (`instantValue`), et identique dans
/// `state.value` / `saveAndValidate()`.
///
/// Saisie : sélecteur d'indicatif (France par défaut) + numéro national ;
/// espaces, points, tirets et parenthèses sont ignorés, le « 0 » interurbain
/// est retiré (06 12 34 56 78 → +33612345678). Un numéro commençant par « + »
/// ou « 00 » est pris tel quel comme international.
///
/// Validation (au `validate()` du formulaire) : vide → erreur seulement si
/// [required] ; sinon le numéro doit être valide pour son pays
/// (`phone_numbers_parser`, métadonnées libphonenumber).
class PhoneField extends StatelessWidget {
  final String name;
  final String? initialValue;
  final String? labelText;
  final bool required;
  final bool enabled;

  /// Appelé à chaque modification (frappe ou changement d'indicatif) avec le
  /// numéro international complet, ou `null` si le champ est vidé.
  final void Function(String?)? onChanged;

  const PhoneField({
    super.key,
    required this.name,
    this.initialValue,
    this.labelText = 'Téléphone',
    this.required = false,
    this.enabled = true,
    this.onChanged,
  });

  static final RegExp _separators = RegExp(r'[\s.\-()/]');
  static final RegExp _nonDigits = RegExp(r'\D');

  /// Converts any stored phone value to full international format.
  /// Numbers without a + prefix are assumed French (+33).
  ///
  /// Também remove separadores, converte `00…` em `+…` e repara o legado
  /// `+330…` (0 interurbano gravado pelo campo antigo) → `+33…`.
  /// Idempotente: `normalize(normalize(x)) == normalize(x)`.
  static String? normalize(String? v) {
    if (v == null) return null;
    var s = v.trim().replaceAll(_separators, '');
    if (s.isEmpty) return null;
    if (s.startsWith('00')) s = '+${s.substring(2)}';
    if (s.startsWith('+')) {
      final digits = s.substring(1).replaceAll(_nonDigits, '');
      return digits.isEmpty ? null : _repairTrunk('+$digits');
    }
    final digits = s.replaceAll(_nonDigits, '');
    if (digits.isEmpty) return null;
    if (digits.startsWith('0')) return '+33${digits.substring(1)}';
    return '+33$digits';
  }

  /// `+330612…` → `+33612…` (só para indicativos com 0 interurbano).
  static String _repairTrunk(String full) {
    for (final c in kPhoneCountries) {
      if (c.trunkZero && full.startsWith('${c.dial}0')) {
        return '${c.dial}${full.substring(c.dial.length + 1)}';
      }
    }
    return full;
  }

  /// Monta o número internacional a partir do texto digitado e do indicativo
  /// selecionado. `null` se não houver dígito.
  @visibleForTesting
  static String? compose(String raw, PhoneCountry country) {
    var s = raw.trim().replaceAll(_separators, '');
    if (s.isEmpty) return null;
    if (s.startsWith('00')) s = '+${s.substring(2)}';
    if (s.startsWith('+')) return normalize(s);
    var national = s.replaceAll(_nonDigits, '');
    if (national.isEmpty) return null;
    if (country.trunkZero && national.startsWith('0')) {
      national = national.substring(1);
      if (national.isEmpty) return null;
    }
    return '${country.dial}$national';
  }

  /// Decompõe um número internacional em (indicativo da lista, parte
  /// nacional). Indicativo fora da lista → (França, número completo com « + »),
  /// o que garante o round-trip exato (`compose` devolve o mesmo número).
  @visibleForTesting
  static (PhoneCountry, String) split(String? full) {
    if (full == null || full.isEmpty) return (_kDefaultCountry, '');
    if (!full.startsWith('+')) return (_kDefaultCountry, full);
    PhoneCountry? best;
    for (final c in kPhoneCountries) {
      if (full.startsWith(c.dial) &&
          (best == null || c.dial.length > best.dial.length)) {
        best = c;
      }
    }
    if (best == null) return (_kDefaultCountry, full);
    return (best, full.substring(best.dial.length));
  }

  /// Validação: vazio → erro só se [required]; senão número válido para o
  /// país (padrões libphonenumber).
  @visibleForTesting
  static String? validate(String? value, {bool required = false}) {
    if (value == null || value.isEmpty) {
      return required ? 'Champ obligatoire' : null;
    }
    try {
      final parsed = pnp.PhoneNumber.parse(value);
      return parsed.isValid() ? null : 'Numéro de téléphone invalide';
    } catch (_) {
      return 'Numéro de téléphone invalide';
    }
  }

  /// Reads the full international phone number from a [FormBuilderState].
  ///
  /// Uses [instantValue] (not [value]) so the number is available even when
  /// the form's `save()` was never called — `value` only reflects `_savedValue`,
  /// which stays empty until `save()`/`saveAndValidate()` runs. The field value
  /// is already the complete international number (e.g. "+33612345678").
  static String? fullNumberFromState(
    FormBuilderState? state,
    String fieldName,
  ) {
    final val = state?.instantValue[fieldName] as String?;
    return (val != null && val.isNotEmpty) ? val : null;
  }

  @override
  Widget build(BuildContext context) {
    final initial = normalize(initialValue);
    return _PhoneFormField(
      name: name,
      initialValue: initial,
      enabled: enabled,
      decoration: InputDecoration(labelText: labelText),
      // Valor já gravado e NÃO editado passa sempre: o campo antigo não
      // validava nada, e uma ficha (fournisseur, garant…) com um telefone
      // legado inválido não pode ficar impossível de salvar por causa dele.
      validator: (v) => (v != null && v.isNotEmpty && v == initial)
          ? null
          : validate(v, required: required),
      onChanged: onChanged,
    );
  }
}

class _PhoneFormField extends FormBuilderFieldDecoration<String> {
  _PhoneFormField({
    required super.name,
    super.initialValue,
    super.enabled,
    super.decoration,
    super.validator,
    super.onChanged,
  }) : super(
          builder: (FormFieldState<String?> field) {
            final state = field as _PhoneFormFieldState;
            return TextField(
              controller: state._controller,
              focusNode: state.effectiveFocusNode,
              enabled: state.enabled,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumber],
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s.\-()]')),
              ],
              decoration: state.decoration.copyWith(
                prefixIcon: state._countrySelector(),
              ),
              onChanged: state._onTextChanged,
            );
          },
        );

  @override
  FormBuilderFieldDecorationState<_PhoneFormField, String> createState() =>
      _PhoneFormFieldState();
}

class _PhoneFormFieldState
    extends FormBuilderFieldDecorationState<_PhoneFormField, String> {
  final TextEditingController _controller = TextEditingController();
  PhoneCountry _country = _kDefaultCountry;

  /// Último valor produzido pela própria digitação — evita reescrever o texto
  /// (e perder os espaços digitados) quando o `didChange` vem de nós mesmos.
  String? _lastComposed;

  @override
  void initState() {
    super.initState();
    _syncFrom(initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Valor externo (initialValue, `reset()`, `patchValue`) → texto + país.
  void _syncFrom(String? value) {
    final (country, national) = PhoneField.split(PhoneField.normalize(value));
    _country = country;
    _lastComposed = value;
    if (_controller.text != national) _controller.text = national;
  }

  @override
  void didChange(String? value) {
    super.didChange(value);
    if (value != _lastComposed) _syncFrom(value);
  }

  void _onTextChanged(String text) {
    _emit(PhoneField.compose(text, _country));
  }

  void _onCountryChanged(PhoneCountry? c) {
    if (c == null) return;
    setState(() => _country = c);
    _emit(PhoneField.compose(_controller.text, c));
  }

  void _emit(String? v) {
    _lastComposed = v;
    didChange(v);
  }

  Widget _countrySelector() {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      child: Semantics(
        label: 'Indicatif pays',
        child: DropdownButtonHideUnderline(
          child: DropdownButton<PhoneCountry>(
            value: _country,
            isDense: true,
            onChanged: enabled ? _onCountryChanged : null,
            selectedItemBuilder: (_) => [
              for (final c in kPhoneCountries)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('${c.iso} ${c.dial}'),
                ),
            ],
            items: [
              for (final c in kPhoneCountries)
                DropdownMenuItem<PhoneCountry>(
                  value: c,
                  child: Text('${c.name} (${c.dial})'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
