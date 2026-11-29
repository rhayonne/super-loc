import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/presentation/my_app.dart'
    show appLocalizationsDelegates, appSupportedLocales;
import 'package:habitafrance/presentation/widgets/app_date_picker.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

/// Résultat du dernier pop-up (`null` = annulé / pas encore fermé).
DateTime? _result;
bool _closed = false;

Future<void> _open(
  WidgetTester tester, {
  DateTime? initial,
  DateTime? firstDate,
  DateTime? lastDate,
  DateTime? focusDate,
  bool showShortcuts = true,
  bool showFutureShortcuts = true,
  bool birth = false,
}) async {
  tester.view.physicalSize = const Size(800, 1300);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _result = null;
  _closed = false;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.current,
      locale: const Locale('fr'),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: appSupportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                _result = birth
                    ? await showAppBirthDatePicker(
                        context,
                        initial: initial,
                        firstDate: firstDate,
                        lastDate: lastDate,
                      )
                    : await showAppDatePicker(
                        context,
                        initial: initial,
                        firstDate: firstDate,
                        lastDate: lastDate,
                        focusDate: focusDate,
                        showShortcuts: showShortcuts,
                        showFutureShortcuts: showFutureShortcuts,
                      );
                _closed = true;
              },
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ouvrir'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

final _field = find.byKey(const Key('date_picker_field'));
final _title = find.byKey(const Key('date_picker_title'));
final _grid = find.byKey(const Key('date_picker_grid'));
final _prev = find.byTooltip('Mois précédent');

/// `Enregistrer` est un `FilledButton.icon` (sous-type) : on cherche par
/// prédicat, pas par type exact.
Finder get _saveBtn => find.ancestor(
      of: find.text('Enregistrer'),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    );

bool _saveEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_saveBtn).onPressed != null;

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text;

Color? _dayColor(WidgetTester tester, int day) {
  final text = find.descendant(
    of: find.byKey(Key('date_picker_day_$day')),
    matching: find.text('$day'),
  );
  return tester.widget<Text>(text).style?.color;
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('parseFrenchDate', () {
    test('accepte une date valide', () {
      expect(parseFrenchDate('15/03/1999'), DateTime(1999, 3, 15));
      expect(parseFrenchDate('29/02/2020'), DateTime(2020, 2, 29));
    });
    test('refuse incomplet, inexistant ou absurde', () {
      expect(parseFrenchDate('15/03/199'), isNull);
      expect(parseFrenchDate('31/02/2020'), isNull);
      expect(parseFrenchDate('29/02/2021'), isNull);
      expect(parseFrenchDate('00/01/2020'), isNull);
      expect(parseFrenchDate('10/13/2020'), isNull);
      expect(parseFrenchDate('01/01/0001'), isNull);
      expect(parseFrenchDate(''), isNull);
    });
  });

  group('defaultBirthFocusDate', () {
    test('aujourd\'hui − 25 ans par défaut', () {
      expect(defaultBirthFocusDate(now: DateTime(2026, 11, 16)),
          DateTime(2001, 11, 16));
    });
    test('ramenée dans les limites', () {
      expect(
        defaultBirthFocusDate(
          now: DateTime(2026, 11, 16),
          yearsAgo: 10,
          lastDate: DateTime(2010, 11, 16),
        ),
        DateTime(2016 - 6, 11, 16),
      );
      expect(
        defaultBirthFocusDate(
          now: DateTime(2026, 11, 16),
          yearsAgo: 200,
          firstDate: DateTime(1920),
        ),
        DateTime(1920),
      );
    });
  });

  group('saisie au clavier', () {
    testWidgets('date valide : synchronise le calendrier et se valide',
        (tester) async {
      await _open(tester, focusDate: DateTime(2001, 6, 1));
      await tester.enterText(_field, '15031999');
      await tester.pump();

      expect(_fieldText(tester), '15/03/1999'); // « / » insérés seuls
      expect(find.text('Mars 1999'), findsOneWidget); // calendrier suivi
      expect(find.text('Lundi 15 mars 1999'), findsOneWidget);
      expect(_saveEnabled(tester), isTrue);

      await tester.tap(_saveBtn);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_closed, isTrue);
      expect(_result, DateTime(1999, 3, 15));
    });

    testWidgets('lettres ignorées, 8 chiffres max', (tester) async {
      await _open(tester);
      await tester.enterText(_field, 'ab12/03/1999999');
      await tester.pump();
      expect(_fieldText(tester), '12/03/1999');
    });

    testWidgets('date inexistante (31/02) : message + Enregistrer bloqué',
        (tester) async {
      await _open(tester);
      await tester.enterText(_field, '31022020');
      await tester.pump();

      expect(find.text('Date inexistante'), findsOneWidget);
      expect(_saveEnabled(tester), isFalse);
    });

    testWidgets('date incomplète : pas d\'erreur criée, mais pas validable',
        (tester) async {
      await _open(tester);
      await tester.enterText(_field, '1503');
      await tester.pump();

      expect(find.text('Date inexistante'), findsNothing);
      expect(_saveEnabled(tester), isFalse);
    });

    testWidgets('hors limites : message avec les bornes + bloqué',
        (tester) async {
      await _open(
        tester,
        firstDate: DateTime(1920),
        lastDate: DateTime(2010, 11, 16),
        focusDate: DateTime(2001, 1, 1),
      );
      await tester.enterText(_field, '01012015');
      await tester.pump();

      expect(find.textContaining('Date hors limites'), findsOneWidget);
      expect(find.textContaining('01/01/1920'), findsOneWidget);
      expect(_saveEnabled(tester), isFalse);

      // Une date valide ensuite efface l'erreur.
      await tester.enterText(_field, '01011999');
      await tester.pump();
      expect(find.textContaining('Date hors limites'), findsNothing);
      expect(_saveEnabled(tester), isTrue);
    });

    testWidgets('clic sur un jour : le champ est mis à jour', (tester) async {
      await _open(tester, focusDate: DateTime(1999, 3, 1));
      await tester.tap(find.byKey(const Key('date_picker_day_12')));
      await tester.pump();

      expect(_fieldText(tester), '12/03/1999');
      expect(_saveEnabled(tester), isTrue);
    });

    testWidgets('Réinitialiser vide le champ', (tester) async {
      await _open(tester, initial: DateTime(1999, 3, 15));
      expect(_fieldText(tester), '15/03/1999');
      await tester.tap(find.text('Réinitialiser'));
      await tester.pump();
      expect(_fieldText(tester), '');
      expect(_saveEnabled(tester), isFalse);
    });
  });

  group('saut mois / année', () {
    testWidgets('titre → année (liste défilante) → mois → jours',
        (tester) async {
      await _open(tester, focusDate: DateTime(2001, 6, 1));
      expect(find.text('Juin 2001'), findsOneWidget);

      await tester.tap(_title);
      await tester.pump();
      expect(find.byKey(const Key('date_picker_years')), findsOneWidget);

      // L'année affichée est visible sans défiler ; 1999 est proche.
      await tester.tap(find.text('1999'));
      await tester.pump();
      expect(find.byKey(const Key('date_picker_months')), findsOneWidget);

      await tester.tap(find.text('Mars'));
      await tester.pump();
      expect(find.text('Mars 1999'), findsOneWidget);
      expect(_grid, findsOneWidget);

      await tester.tap(find.byKey(const Key('date_picker_day_5')));
      await tester.pump();
      expect(_fieldText(tester), '05/03/1999');
    });

    testWidgets('la liste d\'années défile jusqu\'à une année lointaine',
        (tester) async {
      await _open(
        tester,
        firstDate: DateTime(1920),
        lastDate: DateTime(2010, 11, 16),
        focusDate: DateTime(2001, 1, 1),
      );
      await tester.tap(_title);
      await tester.pump();

      expect(find.text('1925'), findsNothing); // hors fenêtre (paresseux)
      await tester.drag(
          find.byKey(const Key('date_picker_years')), const Offset(0, 4000));
      await tester.pump();
      expect(find.text('1925'), findsOneWidget);
      await tester.tap(find.text('1925'));
      await tester.pump();
      await tester.tap(find.text('Déc.'));
      await tester.pump();
      expect(find.text('Décembre 1925'), findsOneWidget);
    });

    testWidgets('mois hors limites grisés et non cliquables', (tester) async {
      await _open(
        tester,
        firstDate: DateTime(1920),
        lastDate: DateTime(2010, 11, 16),
        focusDate: DateTime(2010, 6, 1),
      );
      await tester.tap(_title);
      await tester.pump();
      await tester.tap(find.text('2010'));
      await tester.pump();
      await tester.tap(find.text('Déc.')); // après la limite : sans effet
      await tester.pump();
      expect(find.byKey(const Key('date_picker_months')), findsOneWidget);
      await tester.tap(find.text('Nov.'));
      await tester.pump();
      expect(find.text('Novembre 2010'), findsOneWidget);
    });
  });

  group('mise en page stable', () {
    testWidgets('toujours 6 lignes : la flèche « Mois précédent » ne bouge pas',
        (tester) async {
      // Fév. 2021 = 4 semaines, mars 2021 = 5, août 2021 = 6.
      await _open(tester, focusDate: DateTime(2021, 2, 1));
      final prevPos = tester.getTopLeft(_prev);
      final gridSize = tester.getSize(_grid);
      expect(gridSize.height, 44.0 * 6);
      expect(find.byKey(const Key('date_picker_day_28')), findsOneWidget);
      expect(find.byKey(const Key('date_picker_day_29')), findsNothing);

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byTooltip('Mois suivant'));
        await tester.pump();
        expect(tester.getTopLeft(_prev), prevPos,
            reason: 'la flèche a bougé au mois +${i + 1}');
        expect(tester.getSize(_grid), gridSize);
      }
      expect(find.text('Août 2021'), findsOneWidget);
    });

    testWidgets('une erreur de saisie ne change pas la hauteur', (tester) async {
      await _open(tester, focusDate: DateTime(2021, 2, 1));
      final prevPos = tester.getTopLeft(_prev);
      await tester.enterText(_field, '31022020');
      await tester.pump();
      expect(find.text('Date inexistante'), findsOneWidget);
      expect(tester.getTopLeft(_prev), prevPos);
    });

    testWidgets('vues année/mois : même hauteur que le calendrier',
        (tester) async {
      await _open(tester, focusDate: DateTime(2021, 2, 1));
      final body = find.byKey(const Key('date_picker_body'));
      final h = tester.getSize(body).height;
      await tester.tap(_title);
      await tester.pump();
      expect(tester.getSize(body).height, h);
      expect(tester.getTopLeft(_prev), isNotNull);
    });
  });

  group('jours', () {
    testWidgets('le jour 1 n\'est pas grisé (et se choisit)', (tester) async {
      await _open(
        tester,
        firstDate: DateTime(1920),
        lastDate: DateTime(2010, 11, 16),
        focusDate: DateTime(2010, 11, 1),
      );
      expect(_dayColor(tester, 1), AppColors.onSurface);
      expect(_dayColor(tester, 16), AppColors.onSurface);
      expect(_dayColor(tester, 17), AppColors.outline); // vraiment hors limite

      await tester.tap(find.byKey(const Key('date_picker_day_1')));
      await tester.pump();
      expect(_fieldText(tester), '01/11/2010');
    });
  });

  group('raccourcis', () {
    testWidgets('présents par défaut', (tester) async {
      await _open(tester);
      expect(find.text("Aujourd'hui"), findsOneWidget);
      expect(find.text('Demain'), findsOneWidget);
      expect(find.text('Dans 7 j'), findsOneWidget);
    });

    testWidgets('showFutureShortcuts: false garde « Aujourd\'hui » seulement',
        (tester) async {
      await _open(tester, showFutureShortcuts: false);
      expect(find.text("Aujourd'hui"), findsOneWidget);
      expect(find.text('Demain'), findsNothing);
      expect(find.text('Dans 7 j'), findsNothing);
    });

    testWidgets('showShortcuts: false les retire', (tester) async {
      await _open(tester, showShortcuts: false);
      expect(find.text("Aujourd'hui"), findsNothing);
      expect(find.text('Demain'), findsNothing);
      expect(find.text('Dans 7 j'), findsNothing);
    });

    testWidgets('date de naissance : sans raccourcis, rien de pré-sélectionné',
        (tester) async {
      final now = DateTime.now();
      await _open(
        tester,
        birth: true,
        lastDate: DateTime(now.year - 16, now.month, now.day),
      );
      expect(find.text("Aujourd'hui"), findsNothing);
      expect(find.text('Dans 7 j'), findsNothing);
      // Ouvert sur « il y a 25 ans »…
      expect(_fieldText(tester), '');
      expect(_saveEnabled(tester), isFalse); // …sans date imposée.
      expect(find.textContaining('${now.year - 25}'), findsWidgets);
    });
  });

  group('Titre du mois : jamais tronqué (« Mars 19… »)', () {
    for (final w in [360.0, 400.0, 768.0, 1280.0]) {
      testWidgets('« Mai 2026 » entier à ${w.toInt()} px', (tester) async {
        await initializeDateFormatting('fr');
        await _open(tester, initial: DateTime(2026, 5, 15));
        tester.view.physicalSize = Size(w, 1300);
        await tester.pump();
        final label = find.descendant(
          of: _title,
          matching: find.text('Mai 2026'),
        );
        expect(label, findsOneWidget);
        final rb = tester.renderObject<RenderParagraph>(label);
        expect(rb.didExceedMaxLines, isFalse);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
