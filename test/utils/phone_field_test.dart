import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/utils/phone_field.dart';

/// `PhoneField` próprio (substitui `form_builder_phone_field`, Fase 1 da
/// migração material_ui). Cobre a semântica do valor — é ela que vai ao banco.
void main() {
  group('PhoneField.normalize', () {
    test('national FR → +33', () {
      expect(PhoneField.normalize('0612345678'), '+33612345678');
      expect(PhoneField.normalize('06 12 34 56 78'), '+33612345678');
      expect(PhoneField.normalize('612345678'), '+33612345678');
    });

    test('international inchangé, séparateurs retirés', () {
      expect(PhoneField.normalize('+33612345678'), '+33612345678');
      expect(PhoneField.normalize('+33 6 12 34 56 78'), '+33612345678');
      expect(PhoneField.normalize('0033612345678'), '+33612345678');
    });

    test('répare le legado +330… (0 interurbain) ', () {
      expect(PhoneField.normalize('+330612345678'), '+33612345678');
      expect(PhoneField.normalize('+320471234567'), '+32471234567');
    });

    test('indicatif inconnu de la liste : round-trip exact', () {
      expect(PhoneField.normalize('+4207771234567'), '+4207771234567');
      final (country, national) = PhoneField.split('+4207771234567');
      expect(PhoneField.compose(national, country), '+4207771234567');
    });

    test('vide / null → null ; idempotent', () {
      expect(PhoneField.normalize(null), isNull);
      expect(PhoneField.normalize('  '), isNull);
      const v = '+33612345678';
      expect(PhoneField.normalize(PhoneField.normalize(v)), v);
    });
  });

  group('PhoneField.validate', () {
    test('FR valide / invalide', () {
      expect(PhoneField.validate('+33612345678'), isNull);
      expect(PhoneField.validate('+33123'), isNotNull);
    });

    test('BE / CH valides', () {
      expect(PhoneField.validate('+32471234567'), isNull);
      expect(PhoneField.validate('+41791234567'), isNull);
    });

    test('vide : erreur seulement si required', () {
      expect(PhoneField.validate(null), isNull);
      expect(PhoneField.validate(''), isNull);
      expect(PhoneField.validate(null, required: true), 'Champ obligatoire');
    });
  });

  group('PhoneField (widget)', () {
    late GlobalKey<FormBuilderState> formKey;

    Future<void> pump(
      WidgetTester tester, {
      String? initialValue,
      bool required = false,
      void Function(String?)? onChanged,
    }) async {
      formKey = GlobalKey<FormBuilderState>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: FormBuilder(
            key: formKey,
            child: PhoneField(
              name: 'phone',
              initialValue: initialValue,
              required: required,
              onChanged: onChanged,
            ),
          ),
        ),
      ));
    }

    Finder textField() => find.byType(TextField);

    testWidgets('saisie FR → +33… lisible sans save()', (tester) async {
      await pump(tester);
      await tester.enterText(textField(), '06 12 34 56 78');
      await tester.pump();
      expect(
        PhoneField.fullNumberFromState(formKey.currentState, 'phone'),
        '+33612345678',
      );
      // Le texte saisi (avec espaces) n'est pas réécrit pendant la frappe.
      expect(
        tester.widget<TextField>(textField()).controller!.text,
        '06 12 34 56 78',
      );
    });

    testWidgets('saveAndValidate renvoie le même numéro complet',
        (tester) async {
      await pump(tester);
      await tester.enterText(textField(), '612345678');
      await tester.pump();
      expect(formKey.currentState!.saveAndValidate(), isTrue);
      expect(formKey.currentState!.value['phone'], '+33612345678');
    });

    testWidgets('numéro invalide + required → validate() échoue',
        (tester) async {
      await pump(tester, required: true);
      await tester.enterText(textField(), '123');
      await tester.pump();
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Numéro de téléphone invalide'), findsOneWidget);
    });

    testWidgets('legado inválido não editado não bloqueia o save',
        (tester) async {
      await pump(tester, initialValue: '+33123');
      expect(formKey.currentState!.saveAndValidate(), isTrue);
      expect(formKey.currentState!.value['phone'], '+33123');
      // Uma vez editado, a validação volta a valer.
      await tester.enterText(textField(), '124');
      await tester.pump();
      expect(formKey.currentState!.saveAndValidate(), isFalse);
    });

    testWidgets('vide + required → Champ obligatoire', (tester) async {
      await pump(tester, required: true);
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Champ obligatoire'), findsOneWidget);
    });

    testWidgets('vide + optionnel → null et valide', (tester) async {
      await pump(tester);
      expect(formKey.currentState!.validate(), isTrue);
      expect(
        PhoneField.fullNumberFromState(formKey.currentState, 'phone'),
        isNull,
      );
      await tester.enterText(textField(), '0612345678');
      await tester.pump();
      await tester.enterText(textField(), '');
      await tester.pump();
      expect(formKey.currentState!.instantValue['phone'], isNull);
    });

    for (final initial in [
      '0612345678',
      '+33612345678',
      '+330612345678', // legado gravado pelo campo antigo
    ]) {
      testWidgets('valeur initiale $initial → +33612345678', (tester) async {
        await pump(tester, initialValue: initial);
        expect(
          PhoneField.fullNumberFromState(formKey.currentState, 'phone'),
          '+33612345678',
        );
        expect(
          tester.widget<TextField>(textField()).controller!.text,
          '612345678',
        );
        expect(find.text('FR +33'), findsOneWidget);
      });
    }

    testWidgets('valeur initiale BE → indicatif +32 sélectionné',
        (tester) async {
      await pump(tester, initialValue: '+32471234567');
      expect(find.text('BE +32'), findsOneWidget);
      expect(
        tester.widget<TextField>(textField()).controller!.text,
        '471234567',
      );
      // Édition : l'indicatif BE est conservé.
      await tester.enterText(textField(), '0471 23 45 68');
      await tester.pump();
      expect(formKey.currentState!.instantValue['phone'], '+32471234568');
    });

    testWidgets('indicatif hors liste : jamais +33+…', (tester) async {
      await pump(tester, initialValue: '+4207771234567');
      expect(
        formKey.currentState!.instantValue['phone'],
        '+4207771234567',
      );
      final text = tester.widget<TextField>(textField()).controller!.text;
      expect(text, '+4207771234567');
      // Retaper le même texte ne préfixe pas +33.
      await tester.enterText(textField(), text);
      await tester.pump();
      expect(formKey.currentState!.instantValue['phone'], '+4207771234567');
    });

    testWidgets('onChanged à chaque frappe, avec le numéro complet',
        (tester) async {
      final calls = <String?>[];
      await pump(tester, onChanged: calls.add);
      await tester.enterText(textField(), '06');
      await tester.pump();
      await tester.enterText(textField(), '0612345678');
      await tester.pump();
      await tester.enterText(textField(), '');
      await tester.pump();
      expect(calls, ['+336', '+33612345678', null]);
    });

    testWidgets('changer d’indicatif recompose le numéro', (tester) async {
      await pump(tester);
      await tester.enterText(textField(), '0471234567');
      await tester.pump();
      await tester.tap(find.text('FR +33'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Belgique (+32)').last);
      await tester.pumpAndSettle();
      expect(formKey.currentState!.instantValue['phone'], '+32471234567');
    });

    testWidgets('reset() restaure la valeur initiale (texte + valeur)',
        (tester) async {
      await pump(tester, initialValue: '+33612345678');
      await tester.enterText(textField(), '0700000000');
      await tester.pump();
      expect(formKey.currentState!.instantValue['phone'], '+33700000000');
      formKey.currentState!.reset();
      await tester.pump();
      expect(formKey.currentState!.instantValue['phone'], '+33612345678');
      expect(
        tester.widget<TextField>(textField()).controller!.text,
        '612345678',
      );
    });

    testWidgets('patchValue externe met à jour le texte', (tester) async {
      await pump(tester);
      formKey.currentState!.patchValue({'phone': '+41791234567'});
      await tester.pump();
      expect(find.text('CH +41'), findsOneWidget);
      expect(
        tester.widget<TextField>(textField()).controller!.text,
        '791234567',
      );
    });
  });
}
