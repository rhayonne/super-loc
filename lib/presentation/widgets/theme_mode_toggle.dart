import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/models/theme_ref.dart';
import 'package:habitafrance/theme/app_colors.dart';
import 'package:habitafrance/theme/app_palette.dart';
import 'package:habitafrance/theme/app_typography.dart';
import 'package:habitafrance/theme/theme_controller.dart';

/// Bascule **clair / sombre** — l'interrupteur en pastille du haut de menu.
///
/// ## Ce qu'il fait, et pourquoi c'est dit à la personne
///
/// Ce bouton n'est pas un interrupteur d'affichage temporaire : il **choisit
/// le thème par défaut** de la personne.
///
/// **Un message, mais seulement si une session est ouverte.** Connecté, le
/// choix ne reste pas sur l'écran : il part sur le compte et suivra sur les
/// autres appareils — un effet qu'on ne peut pas deviner, donc on le dit. Non
/// connecté, le choix est retenu sur l'appareil (et sera repris sur le compte à
/// la connexion, via `AuthService.loadThemePreference`), mais il n'y a rien à
/// annoncer que la personne ne voie déjà : l'app vient de changer de couleur
/// sous ses yeux. Un bandeau par-dessus le contenu à chaque clic, pour redire
/// ça, n'est que du bruit.
///
/// L'échec, lui, se dit dans les deux cas : la couleur change quand même, donc
/// rien ne signale que le réglage n'a pas été retenu.
///
/// ## Forme : un interrupteur, pas un bouton
///
/// La pastille glisse d'un bord à l'autre et la piste change de couleur (nuit
/// sombre ↔ orange de jour). L'icône reste du côté **libre** de la piste :
/// c'est ce que fait un interrupteur physique, et ça se lit d'un coup d'œil
/// sans libellé — indispensable quand la barre est repliée à 64 px.
///
/// ## Où il vit
///
/// **En haut**, juste sous le logo, dans l'en-tête partagé des deux barres
/// latérales (`sidebarHeaderWidget` de `app_sidebar.dart`) — donc dans
/// **toutes** les coquilles de l'app, accueil public compris. Un visiteur qui
/// n'a pas de compte y a droit aussi.
///
/// Il se cache tout seul si aucun thème sombre n'est actif (le super admin
/// peut l'avoir désactivé) : mieux vaut pas de bouton qu'un bouton sans effet.
class ThemeModeToggle extends StatefulWidget {
  /// Barre dépliée (pastille + libellé) ou repliée (pastille seule + tooltip).
  final bool extended;

  const ThemeModeToggle({super.key, required this.extended});

  @override
  State<ThemeModeToggle> createState() => _ThemeModeToggleState();
}

class _ThemeModeToggleState extends State<ThemeModeToggle> {
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final cible = await ThemeController.instance.pickToggleTarget();
      if (cible == null) {
        _say(messenger, 'Aucun thème disponible pour cette bascule.');
        return;
      }
      final signedIn = AuthService.isLoggedIn;
      try {
        // Applique + retient (appareil, et compte si connecté).
        await AuthService.saveThemePreference(cible);
        // Message **seulement pour une session ouverte**. Connecté, la bascule
        // a une portée qui dépasse l'écran (elle part sur le compte et suivra
        // sur les autres appareils) : ça se dit. Non connecté, il ne se passe
        // rien d'autre que ce qui est déjà sous les yeux — l'app a changé de
        // couleur. Annoncer l'évidence par-dessus le contenu, à chaque clic,
        // c'est du bruit.
        if (signedIn) _say(messenger, _confirmation(cible));
      } catch (_) {
        // Là, en revanche, on parle dans les deux cas : le réglage n'a PAS été
        // retenu, et ça ne se voit pas — la couleur, elle, a bien changé. Sans
        // message, la personne le découvrirait au prochain chargement.
        _say(
          messenger,
          signedIn
              ? '${cible.label} appliqué sur cet appareil. Le réglage n\'a pas '
                    'pu être enregistré sur votre compte : il ne suivra pas '
                    'sur vos autres appareils.'
              : '${cible.label} appliqué. Le réglage n\'a pas pu être '
                    'enregistré sur cet appareil : il sera perdu au prochain '
                    'chargement.',
          // Un échec mérite un peu plus de temps de lecture que la confirmation.
          duration: const Duration(seconds: 6),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Le message de confirmation — réservé aux personnes connectées (voir
  /// [_toggle]). Court (une ligne, ≤ 70 caractères) : il dit l'essentiel — le
  /// thème est retenu sur le compte, donc sur tous les appareils. Les détails
  /// (où changer) vivent dans « Mon profil › Apparence ».
  String _confirmation(ThemeRef theme) =>
      themeToggleConfirmation(dark: theme.palette.isDark);

  void _say(ScaffoldMessengerState? messenger, String message,
      {Duration duration = kThemeToggleSnackDuration}) {
    if (messenger == null || !mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: duration));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppPalette>(
      valueListenable: ThemeController.instance,
      builder: (context, palette, _) {
        // Pas de thème sombre proposé → pas de bouton (plutôt qu'un bouton
        // inerte). `darkTheme` est vide tant que les thèmes ne sont pas
        // chargés : le bouton apparaît dès que c'est fait.
        if (ThemeController.instance.darkTheme == null) {
          return const SizedBox.shrink();
        }
        final dark = palette.isDark;
        final aide = dark
            ? 'Revenir au thème clair'
            : 'Passer au thème sombre (devient votre thème par défaut)';

        return Semantics(
          toggled: dark,
          label: 'Thème sombre',
          hint: aide,
          child: Tooltip(
            message: aide,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _busy ? null : _toggle,
                borderRadius: BorderRadius.circular(12),
                hoverColor: AppColors.surfaceContainerLow,
                // La forme suit la **largeur réellement disponible**, pas le
                // seul drapeau `extended` : la barre latérale anime sa largeur
                // (240 ↔ 64 px) alors que le drapeau, lui, bascule d'un coup.
                // Se fier au drapeau ferait déborder le libellé pendant toute
                // l'animation. Sous 130 px, on tombe donc sur la pastille
                // seule, quoi qu'en dise l'appelant.
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final large =
                        widget.extended &&
                        (!constraints.maxWidth.isFinite ||
                            constraints.maxWidth >= 130);

                    // La zone tactile fait au moins 44 px de haut (Apple HIG /
                    // WCAG 2.5.5) même quand la pastille dessinée est plus
                    // petite : on ne rétrécit que le dessin, jamais la cible.
                    final interrupteur = ThemeSwitchTrack(
                      dark: dark,
                      compact: !large,
                      busy: _busy,
                    );

                    return Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 4),
                      alignment: Alignment.center,
                      child: large
                          // Déplié : libellé à gauche, interrupteur à droite,
                          // comme une ligne de réglage.
                          ? Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    dark ? 'Thème sombre' : 'Thème clair',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.bodyMd.copyWith(
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                interrupteur,
                              ],
                            )
                          : Center(child: interrupteur),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Le dessin de l'interrupteur : piste colorée + pastille qui glisse + icône
/// du côté resté libre. Aucune interaction ici — le tap est géré par le parent,
/// pour que toute la ligne (libellé compris) soit cliquable.
///
/// Public (et pas `_`) uniquement pour être testable seul : [ThemeModeToggle]
/// se cache tant que les thèmes ne sont pas chargés depuis Supabase, donc un
/// test du dessin ne pourrait pas passer par lui. À ne pas utiliser ailleurs :
/// l'interrupteur de l'app, c'est [ThemeModeToggle].
class ThemeSwitchTrack extends StatelessWidget {
  final bool dark;

  /// Barre repliée → dessin réduit (la piste doit tenir dans 64 px moins les
  /// marges), mais la cible tactile du parent reste entière.
  final bool compact;

  final bool busy;

  const ThemeSwitchTrack({
    super.key,
    required this.dark,
    required this.compact,
    required this.busy,
  });

  @override
  Widget build(BuildContext context) {
    final h = compact ? 22.0 : 28.0;
    final w = compact ? 40.0 : 52.0;
    final marge = compact ? 2.0 : 3.0;
    final knob = h - marge * 2;
    final iconSize = compact ? 12.0 : 15.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: w,
      height: h,
      padding: EdgeInsets.all(marge),
      decoration: BoxDecoration(
        color: dark ? AppColors.nightTrack : AppColors.dayTrack,
        borderRadius: BorderRadius.circular(h / 2),
        // Un liseré discret : sur un thème très sombre, la piste « nuit »
        // se confondrait avec le fond de la barre sans lui.
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Stack(
        children: [
          // L'icône occupe le côté LIBRE de la piste (opposé à la pastille).
          AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: dark ? Alignment.centerLeft : Alignment.centerRight,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: marge),
              child: Icon(
                dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                size: iconSize,
                color: dark ? AppColors.onNightTrack : AppColors.onDayTrack,
              ),
            ),
          ),
          // La pastille. À droite = thème sombre actif (position « allumé »).
          AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: knob,
              height: knob,
              decoration: BoxDecoration(
                color: AppColors.toggleKnob,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.shadowTint.withValues(alpha: 0.28),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              // Pendant l'écriture de la préférence (compte + appareil), la
              // pastille porte le témoin d'attente : le clic a été pris en
              // compte, on ne laisse pas croire à un bouton mort.
              child: busy
                  ? Padding(
                      padding: EdgeInsets.all(compact ? 3 : 4),
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: dark ? AppColors.nightTrack : AppColors.dayTrack,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Durée du snackbar de confirmation de la bascule claire/sombre.
const Duration kThemeToggleSnackDuration = Duration(seconds: 4);

/// Texte de confirmation de la bascule (connecté seulement). Pur et testé :
/// une seule ligne, ≤ 70 caractères.
String themeToggleConfirmation({required bool dark}) => dark
    ? 'Thème sombre activé — retenu sur votre compte.'
    : 'Thème clair rétabli — retenu sur votre compte.';
