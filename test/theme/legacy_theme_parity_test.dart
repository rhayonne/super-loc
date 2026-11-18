import 'package:flutter/material.dart' as legacy;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:habitafrance/theme/app_palette.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/theme/theme_controller.dart';
import 'package:material_ui/material_ui.dart';

/// `AppLegacyTheme.current` (types `flutter/material`, servi aux paquets tiers
/// pas encore migrés) doit rester le **jumeau** de `AppTheme.current`
/// (`material_ui`). Les deux sont écrits à la main à partir des mêmes tokens ;
/// ce test échoue dès qu'une retouche n'a été faite que d'un côté — sinon la
/// barre latérale, les aperçus PDF, le Markdown ou les listes déroulantes
/// pesquisables divergeraient du reste de l'app (en clair comme en sombre).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  final initiale = ThemeController.instance.value;
  tearDown(() => ThemeController.instance.value = initiale);

  const palettes = <String, AppPalette>{
    'ardoise': AppPalettes.ardoise,
    'ocre': AppPalettes.ocre,
    'encre': AppPalettes.encre,
    'sombre': AppPalettes.sombre,
  };

  const states = <Set<WidgetState>>[
    <WidgetState>{},
    {WidgetState.hovered},
    {WidgetState.pressed},
    {WidgetState.disabled},
  ];

  void sameStyle(dynamic m, dynamic l, String what) {
    for (final s in states) {
      expect(l?.backgroundColor?.resolve(s), m?.backgroundColor?.resolve(s),
          reason: '$what.backgroundColor $s');
      expect(l?.foregroundColor?.resolve(s), m?.foregroundColor?.resolve(s),
          reason: '$what.foregroundColor $s');
      expect(l?.textStyle?.resolve(s), m?.textStyle?.resolve(s),
          reason: '$what.textStyle $s');
      expect(l?.padding?.resolve(s), m?.padding?.resolve(s),
          reason: '$what.padding $s');
      expect(l?.minimumSize?.resolve(s), m?.minimumSize?.resolve(s),
          reason: '$what.minimumSize $s');
      expect(l?.side?.resolve(s), m?.side?.resolve(s),
          reason: '$what.side $s');
      expect(l?.shape?.resolve(s), m?.shape?.resolve(s),
          reason: '$what.shape $s');
      expect(l?.elevation?.resolve(s), m?.elevation?.resolve(s),
          reason: '$what.elevation $s');
    }
  }

  void sameBorder(InputBorder? m, legacy.InputBorder? l, String what) {
    expect(l?.borderSide, m?.borderSide, reason: '$what.borderSide');
    expect((l as dynamic)?.borderRadius, (m as dynamic)?.borderRadius,
        reason: '$what.borderRadius');
  }

  for (final e in palettes.entries) {
    testWidgets('thème legacy = thème material_ui — ${e.key}', (tester) async {
      ThemeController.instance.value = e.value;
      final m = AppTheme.current;
      final l = AppLegacyTheme.current;

      // Couleurs de base (et couleurs dérivées que lisent les paquets tiers :
      // sidebarx → primaryColor/hoverColor/cardColor, printing →
      // primaryColor/primaryIconTheme, typeahead → cardColor/hoverColor).
      expect(l.useMaterial3, m.useMaterial3);
      expect(l.brightness, m.brightness);
      expect(l.scaffoldBackgroundColor, m.scaffoldBackgroundColor);
      expect(l.primaryColor, m.primaryColor);
      expect(l.canvasColor, m.canvasColor);
      expect(l.cardColor, m.cardColor);
      expect(l.hoverColor, m.hoverColor);
      expect(l.dividerColor, m.dividerColor);
      expect(l.primaryIconTheme.color, m.primaryIconTheme.color);
      expect(l.iconTheme, m.iconTheme);

      final ms = m.colorScheme, ls = l.colorScheme;
      for (final pair in <String, (Color, Color)>{
        'primary': (ms.primary, ls.primary),
        'onPrimary': (ms.onPrimary, ls.onPrimary),
        'primaryFixed': (ms.primaryFixed, ls.primaryFixed),
        'secondary': (ms.secondary, ls.secondary),
        'tertiary': (ms.tertiary, ls.tertiary),
        'tertiaryFixed': (ms.tertiaryFixed, ls.tertiaryFixed),
        'error': (ms.error, ls.error),
        'onError': (ms.onError, ls.onError),
        'surface': (ms.surface, ls.surface),
        'onSurface': (ms.onSurface, ls.onSurface),
        'onSurfaceVariant': (ms.onSurfaceVariant, ls.onSurfaceVariant),
        'surfaceContainerLowest':
            (ms.surfaceContainerLowest, ls.surfaceContainerLowest),
        'surfaceContainerLow': (ms.surfaceContainerLow, ls.surfaceContainerLow),
        'surfaceContainer': (ms.surfaceContainer, ls.surfaceContainer),
        'surfaceContainerHigh':
            (ms.surfaceContainerHigh, ls.surfaceContainerHigh),
        'surfaceContainerHighest':
            (ms.surfaceContainerHighest, ls.surfaceContainerHighest),
        'outline': (ms.outline, ls.outline),
        'outlineVariant': (ms.outlineVariant, ls.outlineVariant),
        'inverseSurface': (ms.inverseSurface, ls.inverseSurface),
        'shadow': (ms.shadow, ls.shadow),
        'surfaceTint': (ms.surfaceTint, ls.surfaceTint),
      }.entries) {
        expect(pair.value.$2, pair.value.$1, reason: 'colorScheme.${pair.key}');
      }

      final mt = m.textTheme, lt = l.textTheme;
      expect(lt.bodyMedium, mt.bodyMedium);
      expect(lt.bodyLarge, mt.bodyLarge);
      expect(lt.titleMedium, mt.titleMedium);
      expect(lt.titleSmall, mt.titleSmall);
      expect(lt.labelLarge, mt.labelLarge);
      expect(lt.headlineSmall, mt.headlineSmall);
      expect(lt.displayLarge, mt.displayLarge);

      // Champs (dropdown_search : champ + recherche du popup).
      final mi = m.inputDecorationTheme, li = l.inputDecorationTheme;
      expect(li.filled, mi.filled);
      expect(li.fillColor, mi.fillColor);
      expect(li.contentPadding, mi.contentPadding);
      expect(li.hintStyle, mi.hintStyle);
      expect(li.labelStyle, mi.labelStyle);
      sameBorder(mi.border, li.border, 'border');
      sameBorder(mi.enabledBorder, li.enabledBorder, 'enabledBorder');
      sameBorder(mi.focusedBorder, li.focusedBorder, 'focusedBorder');
      sameBorder(mi.errorBorder, li.errorBorder, 'errorBorder');
      sameBorder(
          mi.focusedErrorBorder, li.focusedErrorBorder, 'focusedErrorBorder');

      // Composants.
      expect(l.appBarTheme.backgroundColor, m.appBarTheme.backgroundColor);
      expect(l.appBarTheme.foregroundColor, m.appBarTheme.foregroundColor);
      expect(l.appBarTheme.titleTextStyle, m.appBarTheme.titleTextStyle);
      expect(l.cardTheme.color, m.cardTheme.color);
      expect(l.cardTheme.elevation, m.cardTheme.elevation);
      expect(l.cardTheme.shadowColor, m.cardTheme.shadowColor);
      expect(l.cardTheme.shape, m.cardTheme.shape);
      expect(l.dividerTheme.color, m.dividerTheme.color);
      expect(l.dividerTheme.thickness, m.dividerTheme.thickness);
      expect(l.chipTheme.backgroundColor, m.chipTheme.backgroundColor);
      expect(l.chipTheme.labelStyle, m.chipTheme.labelStyle);
      expect(l.chipTheme.side, m.chipTheme.side);
      expect(l.dialogTheme.backgroundColor, m.dialogTheme.backgroundColor);
      expect(l.dialogTheme.shape, m.dialogTheme.shape);
      expect(l.dialogTheme.titleTextStyle, m.dialogTheme.titleTextStyle);
      expect(l.bottomSheetTheme.backgroundColor,
          m.bottomSheetTheme.backgroundColor);
      expect(l.snackBarTheme.backgroundColor, m.snackBarTheme.backgroundColor);
      expect(l.snackBarTheme.contentTextStyle,
          m.snackBarTheme.contentTextStyle);
      expect(l.drawerTheme.backgroundColor, m.drawerTheme.backgroundColor);
      expect(l.tabBarTheme.labelColor, m.tabBarTheme.labelColor);
      expect(l.tabBarTheme.unselectedLabelColor,
          m.tabBarTheme.unselectedLabelColor);
      expect(l.tabBarTheme.indicator, m.tabBarTheme.indicator);
      expect(l.tabBarTheme.labelStyle, m.tabBarTheme.labelStyle);

      sameStyle(m.elevatedButtonTheme.style, l.elevatedButtonTheme.style,
          'elevatedButton');
      sameStyle(m.filledButtonTheme.style, l.filledButtonTheme.style,
          'filledButton');
      sameStyle(m.outlinedButtonTheme.style, l.outlinedButtonTheme.style,
          'outlinedButton');
      sameStyle(
          m.textButtonTheme.style, l.textButtonTheme.style, 'textButton');
    });
  }

  testWidgets('LegacyMaterialScope fournit thème + localisations legacy ; '
      'material_ui reste en français', (tester) async {
    ThemeController.instance.value = AppPalettes.sombre;
    late legacy.ThemeData vu;
    late legacy.MaterialLocalizations l10n;
    late MaterialLocalizations l10nModerne;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.current,
        locale: const Locale('fr'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('fr'), Locale('en')],
        home: LegacyMaterialScope(
          child: Builder(builder: (context) {
            vu = legacy.Theme.of(context);
            l10n = legacy.MaterialLocalizations.of(context);
            l10nModerne = MaterialLocalizations.of(context);
            return const SizedBox();
          }),
        ),
      ),
    );
    await tester.pump();
    expect(vu.brightness, Brightness.dark);
    expect(vu.colorScheme.surface, AppTheme.current.colorScheme.surface);
    expect(l10n.okButtonLabel, 'OK');
    expect(l10n.cancelButtonLabel, 'Annuler');
    // Côté material_ui (sélecteurs de date du FormBuilder…) : délégués de
    // `GlobalMaterialLocalizations.delegates` → français aussi.
    expect(l10nModerne.cancelButtonLabel, 'Annuler');
    expect(l10nModerne.datePickerHelpText, isNot('Select date'));
  });
}
