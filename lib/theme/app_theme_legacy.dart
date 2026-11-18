// ⚠️ SEUL fichier de lib/ autorisé à importer `package:flutter/material.dart`
// (préfixé `legacy`). Voir docs/infra/FLUTTER_UPGRADE.md, « Fase 2 ».
import 'package:flutter/material.dart' as legacy;
import 'package:flutter_localizations/flutter_localizations.dart' as legacy_l10n;
import 'package:material_ui/material_ui.dart';

import 'app_button_sizes.dart';
import 'app_colors.dart';
import 'app_radius.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

/// Thème **legacy** (`package:flutter/material.dart`) pour les paquets tiers
/// qui n'ont pas encore migré vers `material_ui`.
///
/// ## Pourquoi ce fichier existe
///
/// L'app est en `material_ui` : `Theme.of` de nos écrans lit le `ThemeData`
/// de `material_ui`. Mais `sidebarx`, `printing` (`PdfPreview`),
/// `flutter_markdown`, `flutter_map` (attribution), `dropdown_search` et
/// `flutter_typeahead` importent encore `flutter/material` : ils lisent un
/// **autre** `Theme` (type différent) et, sans rien au-dessus d'eux, tombent
/// sur le thème Material **par défaut** (violet, clair, champs soulignés) — le
/// thème Sombre disparaissait dans ces zones.
///
/// Le `MaterialUiCompatibilityBridge` officiel (déprécié dès sa sortie) ne
/// recopie que `colorScheme`/`textTheme`/`visualDensity`/`platform` : tous les
/// *component themes* (champs remplis à bord arrondi, cartes, diviseurs…)
/// retombaient sur les défauts. Ici on reconstruit le **même** thème que
/// `AppTheme.current`, en types legacy, à partir des mêmes tokens
/// ([AppColors]/[AppTypography]) — il suit donc la palette courante, claire
/// ou sombre, sans rien de plus à faire.
///
/// ## Règle de maintenance
///
/// **Toute modification de `AppTheme.current` doit être reportée ici** (même
/// structure, ligne à ligne, seuls les types Material sont préfixés
/// `legacy.`). `test/theme/legacy_theme_parity_test.dart` compare les deux
/// thèmes sur les 4 palettes intégrées et échoue en cas d'écart.
///
/// À supprimer quand tous ces paquets seront passés à `material_ui`.
abstract final class AppLegacyTheme {
  /// Le ThemeData legacy équivalent à AppTheme.current.
  static legacy.ThemeData get current {
    return legacy.ThemeData(
      useMaterial3: true,
      colorScheme: _scheme(),
      textTheme: _textTheme(),
      scaffoldBackgroundColor: AppColors.background,

      appBarTheme: legacy.AppBarTheme(
        backgroundColor: AppColors.surfaceContainerLowest,
        foregroundColor: AppColors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: true,
        titleTextStyle: AppTypography.titleLg,
        iconTheme: IconThemeData(color: AppColors.onSurface),
      ),

      elevatedButtonTheme: legacy.ElevatedButtonThemeData(
        style: legacy.ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          elevation: 1,
          shadowColor: AppColors.shadowTint.withValues(alpha: 0.15),
          textStyle: AppTypography.labelMd,
          padding: AppButtonSizes.standard.padding,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.borderMd),
          minimumSize: AppButtonSizes.standard.minimumSize,
        ),
      ),

      outlinedButtonTheme: legacy.OutlinedButtonThemeData(
        style: legacy.OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: BorderSide(color: AppColors.outlineVariant),
          textStyle: AppTypography.labelMd,
          padding: AppButtonSizes.standard.padding,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.borderMd),
          minimumSize: AppButtonSizes.standard.minimumSize,
        ),
      ),

      textButtonTheme: legacy.TextButtonThemeData(
        style: legacy.TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          textStyle: AppTypography.labelMd,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.borderMd),
        ),
      ),

      filledButtonTheme: legacy.FilledButtonThemeData(
        style: legacy.FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.onPrimary,
          textStyle: AppTypography.labelMd,
          padding: AppButtonSizes.standard.padding,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.borderMd),
          minimumSize: AppButtonSizes.standard.minimumSize,
        ),
      ),

      tabBarTheme: legacy.TabBarThemeData(
        indicatorSize: legacy.TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(8),
        ),
        dividerColor: legacy.Colors.transparent,
        dividerHeight: 0,
        labelColor: AppColors.onPrimary,
        unselectedLabelColor: AppColors.onSurfaceVariant,
        labelStyle: AppTypography.labelMd.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: AppTypography.labelMd,
        overlayColor: WidgetStatePropertyAll(
          AppColors.primary.withValues(alpha: 0.06),
        ),
      ),

      cardTheme: legacy.CardThemeData(
        color: AppColors.surfaceContainerLowest,
        elevation: 1,
        shadowColor: AppColors.shadowTint.withValues(alpha: 0.08),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.borderMd,
          side: BorderSide(color: AppColors.outlineVariant, width: 1),
        ),
      ),

      inputDecorationTheme: legacy.InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppTypography.bodyMd.copyWith(color: AppColors.outline),
        labelStyle: AppTypography.labelMd.copyWith(
          color: AppColors.onSurfaceVariant,
        ),
        border: legacy.OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.outlineVariant),
        ),
        enabledBorder: legacy.OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.outlineVariant),
        ),
        focusedBorder: legacy.OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: legacy.OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: legacy.OutlineInputBorder(
          borderRadius: AppRadius.borderMd,
          borderSide: BorderSide(color: AppColors.error, width: 1.5),
        ),
      ),

      dividerTheme: legacy.DividerThemeData(
        color: AppColors.outlineVariant,
        thickness: 1,
        space: 1,
      ),

      chipTheme: legacy.ChipThemeData(
        backgroundColor: AppColors.surfaceContainerLow,
        labelStyle: AppTypography.labelSm,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(borderRadius: AppRadius.borderFull),
        side: BorderSide(color: AppColors.outlineVariant),
      ),

      dialogTheme: legacy.DialogThemeData(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.borderXl),
        titleTextStyle: AppTypography.titleLg,
        contentTextStyle: AppTypography.bodyMd,
      ),

      bottomSheetTheme: legacy.BottomSheetThemeData(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
      ),

      snackBarTheme: legacy.SnackBarThemeData(
        backgroundColor: AppColors.inverseSurface,
        contentTextStyle: AppTypography.bodyMd.copyWith(
          color: AppColors.inverseOnSurface,
        ),
        behavior: legacy.SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.borderMd),
      ),

      drawerTheme: legacy.DrawerThemeData(
        backgroundColor: AppColors.surfaceContainerLowest,
      ),

      iconTheme: IconThemeData(color: AppColors.onSurfaceVariant),
    );
  }

  /// Décoration du champ de recherche des popups `dropdown_search` 7
  /// (`TextFieldProps.decoration`), qui attend une `InputDecoration`
  /// **legacy** — `material_ui.InputDecoration` y est refusée à la
  /// compilation. Le reste du style (rempli, bordure arrondie, focus) vient de
  /// l'`inputDecorationTheme` de [current], fourni par [LegacyMaterialScope].
  static legacy.InputDecoration dropdownSearchBoxDecoration({
    String hintText = 'Rechercher…',
  }) => legacy.InputDecoration(
    hintText: hintText,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(
      vertical: AppSpacing.sm,
      horizontal: AppSpacing.sm,
    ),
  );

  static legacy.ColorScheme _scheme() {
    final s = AppColors.scheme;
    return legacy.ColorScheme(
      brightness: s.brightness,
      primary: s.primary,
      onPrimary: s.onPrimary,
      primaryContainer: s.primaryContainer,
      onPrimaryContainer: s.onPrimaryContainer,
      primaryFixed: s.primaryFixed,
      primaryFixedDim: s.primaryFixedDim,
      onPrimaryFixed: s.onPrimaryFixed,
      onPrimaryFixedVariant: s.onPrimaryFixedVariant,
      secondary: s.secondary,
      onSecondary: s.onSecondary,
      secondaryContainer: s.secondaryContainer,
      onSecondaryContainer: s.onSecondaryContainer,
      secondaryFixed: s.secondaryFixed,
      secondaryFixedDim: s.secondaryFixedDim,
      onSecondaryFixed: s.onSecondaryFixed,
      onSecondaryFixedVariant: s.onSecondaryFixedVariant,
      tertiary: s.tertiary,
      onTertiary: s.onTertiary,
      tertiaryContainer: s.tertiaryContainer,
      onTertiaryContainer: s.onTertiaryContainer,
      tertiaryFixed: s.tertiaryFixed,
      tertiaryFixedDim: s.tertiaryFixedDim,
      onTertiaryFixed: s.onTertiaryFixed,
      onTertiaryFixedVariant: s.onTertiaryFixedVariant,
      error: s.error,
      onError: s.onError,
      errorContainer: s.errorContainer,
      onErrorContainer: s.onErrorContainer,
      surface: s.surface,
      onSurface: s.onSurface,
      surfaceDim: s.surfaceDim,
      surfaceBright: s.surfaceBright,
      surfaceContainerLowest: s.surfaceContainerLowest,
      surfaceContainerLow: s.surfaceContainerLow,
      surfaceContainer: s.surfaceContainer,
      surfaceContainerHigh: s.surfaceContainerHigh,
      surfaceContainerHighest: s.surfaceContainerHighest,
      onSurfaceVariant: s.onSurfaceVariant,
      outline: s.outline,
      outlineVariant: s.outlineVariant,
      shadow: s.shadow,
      scrim: s.scrim,
      inverseSurface: s.inverseSurface,
      onInverseSurface: s.onInverseSurface,
      inversePrimary: s.inversePrimary,
      surfaceTint: s.surfaceTint,
    );
  }

  static legacy.TextTheme _textTheme() {
    final t = AppTypography.textTheme;
    return legacy.TextTheme(
      displayLarge: t.displayLarge,
      displayMedium: t.displayMedium,
      displaySmall: t.displaySmall,
      headlineLarge: t.headlineLarge,
      headlineMedium: t.headlineMedium,
      headlineSmall: t.headlineSmall,
      titleLarge: t.titleLarge,
      titleMedium: t.titleMedium,
      titleSmall: t.titleSmall,
      bodyLarge: t.bodyLarge,
      bodyMedium: t.bodyMedium,
      bodySmall: t.bodySmall,
      labelLarge: t.labelLarge,
      labelMedium: t.labelMedium,
      labelSmall: t.labelSmall,
    );
  }
}

/// Fournit aux widgets **legacy** (`flutter/material`) de [child] ce que
/// `material_ui` ne leur donne plus :
///  1. le thème de l'app ([AppLegacyTheme.current]) ;
///  2. les `MaterialLocalizations` legacy (dates, « Coller », infobulles…),
///     dans la locale courante — sans elles un widget legacy lève une
///     assertion ;
///  3. si [material] est vrai, un `Material` legacy **transparent** : un
///     `InkWell`/`ListTile` legacy cherche un ancêtre `Material` *de son type*
///     et le `Scaffold` de `material_ui` n'en est pas un (« No Material widget
///     found »).
///
/// Posé une fois au niveau de l'app (`MaterialApp.builder`, sans [material])
/// **et** autour de chaque widget de paquet legacy (avec [material]) pour que
/// celui-ci se suffise à lui-même (tests, dialogues, overlays).
///
/// Sens inverse : un widget `material_ui` placé DANS un conteneur legacy (ex.
/// le `ListTile` d'une suggestion de `flutter_typeahead`) doit avoir son propre
/// `Material(type: MaterialType.transparency)` de `material_ui`.
class LegacyMaterialScope extends StatelessWidget {
  const LegacyMaterialScope({
    super.key,
    required this.child,
    this.material = true,
  });

  final Widget child;
  final bool material;

  static const _delegates = <LocalizationsDelegate<dynamic>>[
    legacy_l10n.GlobalMaterialLocalizations.delegate,
    legacy_l10n.GlobalCupertinoLocalizations.delegate,
  ];

  @override
  Widget build(BuildContext context) {
    final inner = material
        ? legacy.Material(type: legacy.MaterialType.transparency, child: child)
        : child;
    return legacy.Theme(
      data: AppLegacyTheme.current,
      child: Localizations.override(
        context: context,
        delegates: _delegates,
        child: inner,
      ),
    );
  }
}
