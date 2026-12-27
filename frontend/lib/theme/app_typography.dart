import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Typographie de l'app — **trois rôles**, chacun avec un travail précis.
///
/// Depuis le redesign « mural + conversation » (maquette « TaKolok, proposta de
/// redesign »), la voix de l'app est celle du **mot épinglé sur le frigo de la
/// coloc** : ronde, parlée, jamais administrative.
///
/// ## Pourquoi ces familles
///
/// 1. **Nunito** — le *display* ET le *corps*. Une sans-serif aux terminaisons
///    arrondies : en 900 elle fait des titres francs et chaleureux (« Une
///    chambre, des gens sympas »), en 400–600 elle reste parfaitement lisible à
///    12–16px dans un tableau dense. Une seule famille pour les deux rôles,
///    c'est voulu : la maquette ne change pas de voix entre le titre et la
///    phrase qui suit, elle change de poids.
///
/// 2. **Caveat** — l'*accent manuscrit*. La main sur le mot du frigo : le
///    « salut, futur coloc ! » du haut de page, les numéros des quatre étapes.
///    À employer **avec parcimonie** — une ou deux par écran, jamais pour une
///    information qu'il faut pouvoir lire vite, jamais pour un libellé de
///    bouton ou de champ. C'est une décoration qui parle, pas de l'interface.
///
/// 3. **IBM Plex Mono** — les *données*. Montants, index de compteurs,
///    tantièmes, codes de facture. Les chiffres tabulaires s'alignent
///    verticalement en colonne, ce qu'une police proportionnelle ne fait pas :
///    dans une table de loyers, une virgule qui ne tombe pas au même endroit
///    d'une ligne à l'autre se lit moins vite. Inchangé par le redesign — la
///    main chaleureuse s'arrête là où commencent les chiffres qu'on compare.
///
/// ## Quel token utiliser
///
/// - [displayLg]/[displayMd] — un chiffre de tête, un titre de page d'accueil.
/// - [headlineLg]/[headlineMd] — titre d'écran.
/// - [titleLg]/[titleLs] — titre de carte, de section.
/// - [bodyLg]/[bodyMd] — texte courant.
/// - [labelMd]/[labelSm] — libellés, légendes, en-têtes de colonne.
/// - [handLg]/[handMd] — **l'accent manuscrit**, voir ci-dessus. Décoratif :
///   doublez-le toujours d'un vrai texte si l'information compte.
/// - [dataMd]/[dataSm] — **tout nombre qu'on compare d'une ligne à l'autre**
///   (montants, index, tantièmes, codes). Pas pour du texte.
class AppTypography {
  AppTypography._();

  /// Nunito, à la graisse demandée.
  ///
  /// La graisse est passée **à l'appel** de `google_fonts`, pas ajoutée après
  /// coup avec `copyWith` : c'est elle qui décide quel fichier est chargé
  /// (`Nunito-Black.ttf` pour w900…). Un `copyWith(fontWeight:)` sur un style
  /// demandé sans graisse charge le fichier *Regular* et laisse le moteur
  /// graisser l'image du glyphe — et en production, où
  /// `GoogleFonts.config.allowRuntimeFetching` est à `false`
  /// (`--dart-define=FONTS_BUNDLED=true`), la variante manquante ne se charge
  /// pas du tout. Même règle pour toute nouvelle graisse : l'ajouter ici ET
  /// dans `assets/google_fonts/`.
  static TextStyle _nunito(FontWeight weight) =>
      GoogleFonts.nunito(color: AppColors.onSurface, fontWeight: weight);

  /// Accent manuscrit — Caveat 700. Décoratif, à employer avec parcimonie.
  static TextStyle get _hand => GoogleFonts.caveat(
    color: AppColors.primary,
    fontWeight: FontWeight.w700,
  );

  /// Données — IBM Plex Mono (chiffres alignés).
  /// Même règle que [_nunito] : la graisse est passée à l'appel, sinon c'est
  /// `IBMPlexMono-Regular.ttf` qui est chargé quelle que soit la demande.
  static TextStyle _mono(FontWeight weight) =>
      GoogleFonts.ibmPlexMono(color: AppColors.onSurface, fontWeight: weight);

  // ── Display (Nunito 900) ───────────────────────────────────────────────────
  // La maquette pose les titres en 900 avec un interlettrage légèrement
  // négatif et des lignes serrées (1.04) : les terminaisons rondes de Nunito
  // laissent assez d'air pour que ça ne se referme pas.
  static TextStyle get displayLg => _nunito(FontWeight.w900).copyWith(
    fontSize: 48,
    height: 1.05,
    letterSpacing: -0.96, // -0.02em
  );

  static TextStyle get displayMd => _nunito(FontWeight.w900).copyWith(
    fontSize: 36,
    height: 1.1,
    letterSpacing: -0.54, // -0.015em
  );

  // ── Headline (Nunito 800) ──────────────────────────────────────────────────
  static TextStyle get headlineLg => _nunito(FontWeight.w800).copyWith(
    fontSize: 28,
    height: 1.2,
    letterSpacing: -0.28, // -0.01em
  );

  static TextStyle get headlineMd => _nunito(FontWeight.w800).copyWith(
    fontSize: 22,
    height: 1.25,
  );

  // ── Title (Nunito 700) ─────────────────────────────────────────────────────
  // Un titre de carte vit au milieu du texte : il s'accorde au corps par la
  // famille, et s'en détache par le poids.
  static TextStyle get titleLg =>
      _nunito(FontWeight.w700).copyWith(fontSize: 19, height: 1.35);

  static TextStyle get titleLs =>
      _nunito(FontWeight.w700).copyWith(fontSize: 16, height: 1.3);

  // ── Body (Nunito) ──────────────────────────────────────────────────────────
  static TextStyle get bodyLg =>
      _nunito(FontWeight.w400).copyWith(fontSize: 17, height: 1.55);

  static TextStyle get bodyMd =>
      _nunito(FontWeight.w400).copyWith(fontSize: 15, height: 1.5);

  // ── Label (Nunito 600) ─────────────────────────────────────────────────────
  static TextStyle get labelMd => _nunito(FontWeight.w600).copyWith(
    fontSize: 14,
    height: 1.35,
    letterSpacing: 0.07,
  );

  static TextStyle get labelSm => _nunito(FontWeight.w600).copyWith(
    fontSize: 12,
    height: 1.35,
    letterSpacing: 0.18,
  );

  // ── Accent manuscrit (Caveat) ──────────────────────────────────────────────
  /// La phrase écrite à la main en haut d'une page (« salut, futur coloc ! »).
  /// Décoratif : ne portez jamais là une information qu'on doit lire vite.
  static TextStyle get handLg =>
      _hand.copyWith(fontSize: 30, height: 1.2);

  /// Même main, plus petite : le numéro d'une étape, une annotation de carte.
  static TextStyle get handMd =>
      _hand.copyWith(fontSize: 22, height: 1.25);

  // ── Données (IBM Plex Mono) ────────────────────────────────────────────────
  /// Un montant, un index, un tantième — dans une fiche ou une cellule.
  static TextStyle get dataMd => _mono(FontWeight.w500).copyWith(
    fontSize: 14,
    height: 1.35,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// Même rôle, en plus discret (légende, sous-ligne).
  static TextStyle get dataSm => _mono(FontWeight.w400).copyWith(
    fontSize: 12,
    height: 1.35,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// [TextTheme] Material 3 mappé sur les tokens ci-dessus. Les composants qui
  /// ne déclarent pas de style explicite héritent d'ici.
  static TextTheme get textTheme => TextTheme(
    displayLarge: displayLg,
    displayMedium: displayMd,
    displaySmall: headlineLg,
    headlineLarge: headlineLg,
    headlineMedium: headlineMd,
    headlineSmall: titleLg,
    titleLarge: titleLg,
    titleMedium: bodyLg,
    titleSmall: labelMd,
    bodyLarge: bodyLg,
    bodyMedium: bodyMd,
    bodySmall: labelSm,
    labelLarge: labelMd,
    labelMedium: labelMd,
    labelSmall: labelSm,
  );
}
