import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';

class _EmailInputFormatter extends TextInputFormatter {
  static final _allowed = RegExp(r'[a-zA-Z0-9._%+\-@]');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final filtered =
        newValue.text.split('').where((c) => _allowed.hasMatch(c)).join();
    if (filtered == newValue.text) return newValue;
    return newValue.copyWith(
      text: filtered,
      selection: TextSelection.collapsed(offset: filtered.length),
    );
  }
}

final _emailRegex =
    RegExp(r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$');

class EmailField extends StatelessWidget {
  final String name;
  final String? labelText;
  final bool required;
  final bool enabled;
  final String? initialValue;
  final String? errorText;
  final void Function(String?)? onChanged;

  /// Texte d'exemple dans le champ (ex. « nom@exemple.fr »).
  final String? hintText;

  /// Remplissage automatique (mot de passe enregistré du navigateur).
  final Iterable<String>? autofillHints;

  /// Touche « suivant » / « valider » du clavier.
  final TextInputAction? textInputAction;

  /// Soumission depuis le clavier (touche Entrée).
  final void Function(String?)? onSubmitted;

  const EmailField({
    super.key,
    required this.name,
    this.labelText = 'E-mail',
    this.required = false,
    this.enabled = true,
    this.initialValue,
    this.errorText,
    this.onChanged,
    this.hintText,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return FormBuilderTextField(
      name: name,
      initialValue: initialValue,
      enabled: enabled,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        errorText: errorText,
      ),
      keyboardType: TextInputType.emailAddress,
      inputFormatters: [_EmailInputFormatter()],
      autofillHints: autofillHints,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      onChanged: (v) {
        // Une erreur déjà affichée (ex. après un envoi refusé) est
        // ré-évaluée à chaque frappe : elle disparaît dès que la valeur
        // devient correcte, au lieu de rester rouge jusqu'au prochain envoi.
        // Pas d'erreur affichée → rien (on ne crie pas « invalide » pendant
        // qu'on tape encore l'adresse).
        final field = FormBuilder.of(context)?.fields[name];
        if (field != null && field.hasError) field.validate();
        onChanged?.call(v);
      },
      validator: FormBuilderValidators.compose([
        if (required)
          FormBuilderValidators.required(errorText: 'Champ obligatoire'),
        (v) {
          final value = v?.trim() ?? '';
          if (value.isEmpty) return null;
          return _emailRegex.hasMatch(value) ? null : 'Adresse e-mail invalide';
        },
      ]),
    );
  }
}
