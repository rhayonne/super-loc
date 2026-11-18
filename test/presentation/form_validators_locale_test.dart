import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:habitafrance/presentation/my_app.dart'
    show appLocalizationsDelegates, appSupportedLocales;
import 'package:habitafrance/utils/email_field.dart';
import 'package:material_ui/material_ui.dart';

/// Monte [fields] dans un `FormBuilder` avec la VRAIE configuration de
/// localisation de l'app ([appLocalizationsDelegates]/[appSupportedLocales]),
/// et SANS imposer `locale:` — comme le vrai `MaterialApp`, la langue vient du
/// navigateur/appareil (voir `localesTestValue`).
Future<GlobalKey<FormBuilderState>> _pumpForm(
  WidgetTester tester,
  List<Widget> fields,
) async {
  final key = GlobalKey<FormBuilderState>();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: appSupportedLocales,
      home: Scaffold(
        body: FormBuilder(
          key: key,
          child: Column(children: fields),
        ),
      ),
    ),
  );
  await tester.pump();
  return key;
}

void main() {
  group('configuration de localisation', () {
    test('français uniquement, avec les messages des validateurs', () {
      expect(appSupportedLocales, [const Locale('fr')]);
      expect(appLocalizationsDelegates,
          contains(FormBuilderLocalizations.delegate));
    });
  });

  group('messages par défaut des validateurs (form_builder_validators)', () {
    // Le cas qui a fuité en E2E : un navigateur en ANGLAIS. Avec `en` dans
    // `supportedLocales`, « This field cannot be empty. » s'affichait dans
    // une UI française.
    for (final browser in const [
      Locale('en', 'US'),
      Locale('fr', 'FR'),
      Locale('de', 'DE'), // langue non supportée → repli sur le français
    ]) {
      testWidgets('required() sans errorText en français (navigateur $browser)',
          (tester) async {
        tester.platformDispatcher.localesTestValue = [browser];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);

        final key = await _pumpForm(tester, [
          FormBuilderTextField(
            name: 'f',
            validator: FormBuilderValidators.required(),
          ),
        ]);

        expect(key.currentState!.validate(), isFalse);
        await tester.pump();

        expect(find.text('Ce champ ne peut pas être vide.'), findsOneWidget);
        expect(find.text('This field cannot be empty.'), findsNothing);
      });
    }

    testWidgets('autres validateurs : minLength / email en français',
        (tester) async {
      tester.platformDispatcher.localesTestValue = [const Locale('en', 'US')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);

      final key = await _pumpForm(tester, [
        FormBuilderTextField(
          name: 'a',
          initialValue: 'ab',
          validator: FormBuilderValidators.minLength(5),
        ),
        FormBuilderTextField(
          name: 'b',
          initialValue: 'x',
          validator: FormBuilderValidators.email(),
        ),
      ]);

      expect(key.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.textContaining('This field'), findsNothing);
      expect(find.textContaining('Value must'), findsNothing);
      expect(find.text('Ce champ nécessite une adresse e-mail valide.'),
          findsOneWidget);
      expect(find.textContaining('longueur supérieure ou égale à 5'),
          findsOneWidget);
    });
  });

  group('EmailField', () {
    testWidgets('obligatoire vide : « Champ obligatoire », puis disparaît '
        'dès que l\'adresse est correcte', (tester) async {
      final key = await _pumpForm(tester, [
        const EmailField(name: 'email', required: true),
      ]);

      expect(key.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Champ obligatoire'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a@b');
      await tester.pump();
      // Encore invalide : le message change, il ne reste pas « obligatoire ».
      expect(find.text('Champ obligatoire'), findsNothing);
      expect(find.text('Adresse e-mail invalide'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a@b.fr');
      await tester.pump();
      expect(find.text('Adresse e-mail invalide'), findsNothing);
      expect(find.text('Champ obligatoire'), findsNothing);
    });

    testWidgets('pas d\'erreur criée pendant la première saisie',
        (tester) async {
      await _pumpForm(tester, [
        const EmailField(name: 'email', required: true),
      ]);
      await tester.enterText(find.byType(TextField), 'a@b');
      await tester.pump();
      expect(find.text('Adresse e-mail invalide'), findsNothing);
    });
  });
}
