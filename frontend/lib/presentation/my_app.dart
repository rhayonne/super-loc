import 'dart:async';

import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:material_ui/material_ui.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/datasources/auth_service.dart';
import 'package:habitafrance/data/datasources/immeubles.dart';
import 'package:habitafrance/data/datasources/session_scope.dart';
import 'package:habitafrance/data/permissions/permissions_service.dart';
import 'package:habitafrance/presentation/auth_gate.dart';
import 'package:habitafrance/data/contact_intent.dart';
import 'package:habitafrance/presentation/chambres/chambre_detail_page.dart';
import 'package:habitafrance/presentation/home_page.dart';
import 'package:habitafrance/presentation/login_dialog.dart';
import 'package:habitafrance/presentation/reset_password_page.dart';
import 'package:habitafrance/presentation/users/locataires/completer_inscription_page.dart';
import 'package:habitafrance/presentation/users/locataires/confirmation_locataire_page.dart';
import 'package:habitafrance/presentation/users/locataires/creer_compte_locataire_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/creer_compte_proprietaire_page.dart';
import 'package:habitafrance/presentation/users/proprietaires/proprietaire_profil.dart';
import 'package:habitafrance/presentation/tour/guided_tours.dart';
import 'package:habitafrance/theme/app_palette.dart';
import 'package:habitafrance/theme/app_theme.dart';
import 'package:habitafrance/theme/app_theme_legacy.dart';
import 'package:habitafrance/theme/theme_controller.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Délégués de localisation de l'app (Material + messages des validateurs de
/// formulaire). Extraits en constante pour que les tests exercent la VRAIE
/// configuration.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  ...GlobalMaterialLocalizations.delegates,
  FormBuilderLocalizations.delegate,
];

/// Langues supportées : **français uniquement** (UI 100 % française).
///
/// `en` y figurait : un navigateur en anglais (cas des navigateurs de test
/// E2E, ou d'un visiteur étranger) se voyait alors servir les messages des
/// validateurs en anglais (« This field cannot be empty. ») dans une UI
/// française. Une langue non supportée retombe sur la première de la liste.
const List<Locale> appSupportedLocales = [Locale('fr')];

/// Où mène un lien de récupération (`AuthChangeEvent.passwordRecovery`).
enum RecoveryRoute { completerInscription, resetPassword }

/// Décision pure (testable sans Supabase) : un compte encore `needs_completion`
/// (invité qui n'a pas choisi son mot de passe) va finir son inscription ;
/// tout autre compte (« Mot de passe oublié ») va choisir un nouveau mot de
/// passe.
RecoveryRoute routeForRecoverySession({required bool needsCompletion}) =>
    needsCompletion
        ? RecoveryRoute.completerInscription
        : RecoveryRoute.resetPassword;

/// Un lien de récupération PKCE (`?code=…`) dont l'échange a échoué à
/// l'arrivée ? Décision pure (testable sans Supabase).
///
/// Cas typiques : le *code verifier* du navigateur a été écrasé par une
/// 2e demande « Mot de passe oublié », ou le lien est ouvert dans un autre
/// navigateur/appareil que celui de la demande, ou il est périmé/déjà utilisé.
/// L'échec de l'échange ne laisse PAS de session : sans cette détection la
/// personne retombait sur l'accueil sans explication.
///
/// Les erreurs réseau (`AuthRetryableFetchException`) sont exclues : un lien
/// valide ne doit pas être annoncé « expiré » parce que la connexion a coupé.
bool isFailedRecoveryCodeExchange(Object error, Uri uri) {
  if (error is! AuthException || error is AuthRetryableFetchException) {
    return false;
  }
  // `recovery=1` : posé par PasswordService.recoveryRedirectUrl, pour ne pas
  // confondre avec un lien de confirmation d'inscription (aussi `?code=`).
  return uri.queryParameters.containsKey('code') &&
      uri.queryParameters['recovery'] == '1';
}

/// Message montré quand la session s'est terminée sans que la personne l'ait
/// demandé (jeton expiré / révoqué, inactivité).
const String kSessionExpiredMessage =
    'Votre session a expiré. Reconnectez-vous.';

/// Routes publiques qui gèrent elles-mêmes leur sortie (elles se déconnectent
/// parfois volontairement et doivent rester affichées).
const Set<String> _kSelfManagedRoutes = {
  '/reset-password',
  '/completer-inscription',
  '/confirmation-locataire',
  '/inscription-locataire',
  '/inscription-proprietaire',
};

/// Que faire à la réception d'un `signedOut`.
enum SignedOutAction {
  /// Rien : la page courante gère déjà la sortie.
  none,

  /// Revenir à l'accueil en vidant la pile (sinon une flèche « ← » orpheline
  /// reste sur l'accueil et ramène à un espace qui n'existe plus).
  clearStack,

  /// Vider la pile ET annoncer « Votre session a expiré » + ouvrir le login.
  expiredNotice,
}

/// Décision pure (testable sans Supabase) pour un événement `signedOut`.
///
/// - Sortie **involontaire** (refresh token expiré/révoqué, session absente
///   alors qu'on en avait une, inactivité) → [SignedOutAction.expiredNotice].
/// - Sortie **volontaire** (`userInitiated`) ou venue d'un **autre onglet**
///   (`fromBroadcast`, raison inconnue) → jamais de message ; on vide juste la
///   pile si elle contient encore autre chose que l'accueil.
SignedOutAction actionForSignedOut({
  required SignOutReason? reason,
  required bool fromBroadcast,
  required bool timedOut,
  required bool hadSession,
  required String? topRouteName,
  required bool canPop,
}) {
  final involuntary =
      !fromBroadcast &&
      (timedOut ||
          reason == SignOutReason.sessionExpired ||
          (reason == SignOutReason.sessionMissing && hadSession));
  if (involuntary) return SignedOutAction.expiredNotice;
  if (_kSelfManagedRoutes.contains(topRouteName)) return SignedOutAction.none;
  if (topRouteName == '/' && !canPop) return SignedOutAction.none;
  return SignedOutAction.clearStack;
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final StreamSubscription<AuthState> _authSub;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Au retour au premier plan, on recharge les permissions effectives :
    // si le super admin les a modifiées entre-temps, l'UI se met à jour
    // (gating) sans nécessiter une reconnexion.
    if (state == AppLifecycleState.resumed &&
        Supabase.instance.client.auth.currentSession != null) {
      PermissionsService.instance.load();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      // `initialSession` é emitido quando a sessão é recuperada da URL/Storage
      // durante o boot (caso do link de convite na web). Tratamos junto com
      // `signedIn`/`userUpdated` para não perder o redirecionamento.
      if (state.session != null) _hadSession = true;
      switch (state.event) {
        case AuthChangeEvent.initialSession:
        case AuthChangeEvent.signedIn:
          // Realtime + cache : démarre dès qu'une session est active.
          if (state.session != null) {
            RealtimeService.instance.start();
            PermissionsService.instance.load();
            // Applique le thème choisi par la personne (best-effort).
            AuthService.loadThemePreference();
            // Log de connexion : best-effort, ne bloque pas le flux principal.
            _logConnection();
          }
          // Événement relayé par un AUTRE onglet (BroadcastChannel) : c'est
          // l'onglet qui a ouvert le lien qui mène le parcours, pas celui-ci.
          if (!state.fromBroadcast) _maybeRedirectToCompletion(state.session);
        case AuthChangeEvent.userUpdated:
          if (state.session != null) {
            RealtimeService.instance.start();
            PermissionsService.instance.load();
          }
          if (!state.fromBroadcast) _maybeRedirectToCompletion(state.session);
        case AuthChangeEvent.passwordRecovery:
          // Le GoTrue relaie cet événement aux autres onglets de la même
          // origine : sans ce garde, ouvrir un lien de récupération faisait
          // AUSSI basculer l'autre onglet sur « Nouveau mot de passe ».
          if (state.fromBroadcast) break;
          // Lien reçu par e-mail : GoTrue a ouvert une session temporaire.
          // Deux cas (voir [routeForRecoverySession]) : « Mot de passe oublié »
          // → choisir un nouveau mot de passe ; invitation d'un locataire
          // (`needs_completion`) → finir l'inscription.
          _handleRecoverySession(state.session);
        case AuthChangeEvent.signedOut:
          // Coupe les abonnements et vide le cache au logout.
          RealtimeService.instance.stop();
          PermissionsService.instance.clear();
          ImmeublesDatasource.clearEntrepriseCache();
          SessionScope.clear();
          // Le thème est une préférence personnelle : un visiteur déconnecté
          // retrouve le thème par défaut.
          ThemeController.instance.reset();
          _handleSignedOut(state);
        default:
          break;
      }
    }, onError: (Object error) {
      // Au démarrage, Supabase tente de rafraîchir la session stockée. Si le
      // refresh token n'est plus valide (expiré / révoqué / supprimé côté
      // serveur), gotrue émet une AuthException ici. On nettoie la session
      // locale pour retomber proprement sur l'état déconnecté au lieu de laisser
      // l'exception remonter (« Invalid Refresh Token: Refresh Token Not Found »).
      if (error is AuthException) {
        // Échec de l'échange du code d'un lien de récupération : on l'explique
        // (page « Lien expiré ou déjà utilisé ») avant de nettoyer la session.
        final failedRecovery = isFailedRecoveryCodeExchange(error, Uri.base);
        if (failedRecovery) {
          _openPasswordRecovery(expired: true);
        }
        // Coupure réseau pendant un rafraîchissement : le GoTrue réessaie tout
        // seul, la session reste valable. Déconnecter ici jetait la personne
        // sur l'accueil pour un simple accroc de connexion.
        if (error is AuthRetryableFetchException) return;
        // Une session existait et devient inutilisable → on l'annonce (le
        // `signOut()` ci-dessous est vu comme volontaire par le GoTrue).
        if (!failedRecovery &&
            Supabase.instance.client.auth.currentSession != null) {
          _forceExpiredNotice = true;
        }
        Supabase.instance.client.auth.signOut();
        RealtimeService.instance.stop();
        PermissionsService.instance.clear();
        ImmeublesDatasource.clearEntrepriseCache();
        SessionScope.clear();
      }
    });
    _handleActivationLink();
    _handleRecoveryLinkError();
    _handleTourLink();
    ThemeController.instance.addListener(_onThemeChanged);
    // Thème « principal » (Themes_Reference.is_default) : c'est ce que voit un
    // visiteur non connecté. Si une session est déjà active, le listener
    // ci-dessus appliquera par-dessus le choix personnel de la personne.
    ThemeController.instance.loadDefault();
  }

  /// Le thème a changé → **tout** l'arbre doit se reconstruire.
  ///
  /// Pourquoi ce n'est pas automatique : les écrans lisent `AppColors.<token>`,
  /// un getter statique global. Ils ne dépendent donc d'aucun `InheritedWidget`
  /// et Flutter ne sait pas qu'ils sont périmés — seul le `MaterialApp` se
  /// reconstruit, pas les pages déjà montées dans le `Navigator` (d'où
  /// l'ancien symptôme : « il faut revenir à l'accueil pour voir le thème »).
  ///
  /// On marque donc chaque élément à reconstruire. Contrairement à un
  /// changement de `key` (qui recréerait l'arbre), l'état est **préservé** :
  /// saisie en cours, position de scroll, onglet actif.
  void _onThemeChanged() {
    // Après la frame : `markNeedsBuild` est interdit pendant un build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void visitor(Element el) {
        el.markNeedsBuild();
        el.visitChildren(visitor);
      }

      (context as Element).visitChildren(visitor);
    });
  }

  bool _recoveryOpen = false;
  bool _completionOpen = false;

  /// Une session a-t-elle existé dans cet onglet ? (voir [actionForSignedOut])
  bool _hadSession = false;

  /// Le prochain `signedOut` doit être annoncé comme une expiration (session
  /// invalidée détectée par `onError`).
  bool _forceExpiredNotice = false;
  bool _expiredNoticeOpen = false;

  /// `signedOut` : vide la pile de navigation et, si la sortie n'a pas été
  /// demandée par la personne, explique pourquoi + rouvre le login.
  void _handleSignedOut(AuthState state) {
    final timedOut = AuthService.consumeTimedOutSignOut() || _forceExpiredNotice;
    _forceExpiredNotice = false;
    final hadSession = _hadSession;
    _hadSession = false;
    // Après la frame : l'événement peut arriver avant que le Navigator existe
    // (session périmée détectée au démarrage).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = _navigatorKey.currentState;
      if (nav == null) return;
      String? top;
      nav.popUntil((route) {
        top = route.settings.name;
        return true; // lecture seule : ne dépile rien
      });
      final action = actionForSignedOut(
        reason: state.signOutReason,
        fromBroadcast: state.fromBroadcast,
        timedOut: timedOut,
        hadSession: hadSession,
        topRouteName: top,
        canPop: nav.canPop(),
      );
      if (action == SignedOutAction.none) return;
      nav.pushNamedAndRemoveUntil('/', (r) => false);
      if (action != SignedOutAction.expiredNotice || _expiredNoticeOpen) return;
      _expiredNoticeOpen = true;
      // Encore une frame : l'accueil doit être monté sous le pop-up.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final ctx = _navigatorKey.currentState?.overlay?.context;
        try {
          if (ctx != null && ctx.mounted) {
            await showConnexionDialog(ctx, message: kSessionExpiredMessage);
          }
        } finally {
          _expiredNoticeOpen = false;
        }
      });
    });
  }

  /// Aiguille un lien de récupération selon le compte qu'il vient d'ouvrir.
  ///
  /// Le lien d'activation d'une invitation (edge `invite-locataire`) est un
  /// lien `recovery` GoTrue : il déclenche donc lui aussi `passwordRecovery`.
  /// Si le compte est encore `needs_completion`, on va à
  /// `/completer-inscription` (mot de passe + profil + fin du flag) et NON à
  /// `/reset-password`. Comme `initialSession`/`signedIn` peuvent arriver pour
  /// la même session (et pousser eux aussi `/completer-inscription`), les deux
  /// chemins passent par [_openCompletion], qui fusionne les doublons.
  void _handleRecoverySession(Session? session) {
    final needs = session?.user.userMetadata?['needs_completion'] == true;
    switch (routeForRecoverySession(needsCompletion: needs)) {
      case RecoveryRoute.completerInscription:
        _openCompletion();
      case RecoveryRoute.resetPassword:
        _openPasswordRecovery();
    }
  }

  /// Ouvre `/completer-inscription` (une seule fois par frame).
  void _openCompletion() {
    if (_completionOpen) return;
    _completionOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/completer-inscription',
        (r) => false,
      );
      _completionOpen = false;
    });
  }

  /// `passwordRecovery` → page « Choisir un nouveau mot de passe ». L'événement
  /// est rejoué aux abonnés tardifs (ReplaySubject) et peut donc arriver avant
  /// que le Navigator existe : on diffère après la frame, une seule fois.
  void _openPasswordRecovery({bool expired = false}) {
    if (_recoveryOpen) return;
    _recoveryOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/reset-password',
        (r) => false,
        arguments: expired ? 'expired' : null,
      );
      // La page vit seule dans la pile ; on autorise une nouvelle ouverture
      // si la personne revient plus tard avec un autre lien.
      _recoveryOpen = false;
    });
  }

  /// Un lien de récupération périmé / déjà utilisé revient avec
  /// `error_code=otp_expired` (dans le fragment `#…` ou la query `?…`) au lieu
  /// d'un jeton : on l'annonce plutôt que d'atterrir sur l'accueil sans
  /// explication.
  void _handleRecoveryLinkError() {
    try {
      final uri = Uri.base;
      final params = <String, String>{...uri.queryParameters};
      if (uri.fragment.contains('=')) {
        params.addAll(Uri.splitQueryString(uri.fragment));
      }
      if (params['error_code'] == 'otp_expired') {
        _openPasswordRecovery(expired: true);
      }
    } catch (_) {
      // Fragment non conforme (route classique) : rien à faire.
    }
  }

  /// Lien `?tour=...` (depuis le manuel « Tour guidé ») : amène l'utilisateur
  /// connecté à son espace (AuthGate route par type) pour que le tour démarre.
  /// La navigation efface les query params de l'URL, donc on **mémorise** le
  /// tour dans [PendingTour] ; la page cible (ex. ProprietaireProfil) le
  /// consomme à son montage pour lancer le bon tour.
  void _handleTourLink() {
    final tour = Uri.base.queryParameters['tour'];
    if (tour == null || tour.isEmpty) return;
    PendingTour.value = tour;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigatorKey.currentState?.pushReplacementNamed('/profile');
    });
  }

  /// HÉRITÉ — lien d'activation `?email=...&temp=...` (anciens e-mails déjà
  /// envoyés, qui contenaient le mot de passe temporaire en clair). Les
  /// nouvelles invitations n'utilisent plus ce format : `invite-locataire`
  /// envoie un lien GoTrue à usage unique (`/auth/v1/verify?type=recovery`)
  /// traité par [_handleRecoverySession]. On garde ce chemin tant que des
  /// invitations anciennes peuvent encore être ouvertes ; il est neutralisé
  /// pour un compte dont le mot de passe a changé (invité activé ou « Renvoyer »
  /// : la fonction fait alors tourner le mot de passe).
  ///
  /// Connecte automatiquement le locataire avec son mot de passe temporaire.
  /// Le listener ci-dessus prend le relais (needs_completion) et l'amène au
  /// formulaire de mot de passe. Le compte n'est activé qu'après le changement
  /// de mot de passe.
  Future<void> _handleActivationLink() async {
    final params = Uri.base.queryParameters;
    final email = params['email'];
    final temp = params['temp'];
    if (email == null || temp == null || email.isEmpty || temp.isEmpty) return;
    try {
      final res = await Supabase.instance.client.auth
          .signInWithPassword(email: email, password: temp);
      // 🔒 Ce lien ne sert QU'À activer un compte invité (needs_completion).
      // Pour tout autre compte, on refuse la session ainsi ouverte : sinon un
      // lien forgé `?email=<attaquant>&temp=<son mot de passe>` connecterait la
      // victime au compte de l'attaquant (« login CSRF » — elle y saisirait
      // ensuite ses propres données / signatures).
      final needs = res.user?.userMetadata?['needs_completion'] == true;
      if (!needs) {
        await Supabase.instance.client.auth.signOut();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _navigatorKey.currentState?.pushReplacementNamed('/');
        });
      }
      // needs == true → signedIn → _maybeRedirectToCompletion →
      // /completer-inscription
    } catch (_) {
      // Mot de passe temporaire invalide (déjà changé) → accueil
      // (l'utilisateur peut s'y reconnecter via le pop-up « Se connecter »).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _navigatorKey.currentState?.pushReplacementNamed('/');
      });
    }
  }

  /// Se o usuário ainda precisa definir a senha (`needs_completion`), leva-o
  /// ao formulário. Adiado para pós-frame pois o evento pode chegar antes do
  /// Navigator existir.
  void _maybeRedirectToCompletion(Session? session) {
    final needs = session?.user.userMetadata?['needs_completion'] == true;
    if (!needs) return;
    _openCompletion();
  }

  /// Enregistre la connexion dans `connection_logs` via la edge function.
  /// Best-effort : les erreurs sont ignorées pour ne pas bloquer le flux.
  Future<void> _logConnection() async {
    try {
      await Supabase.instance.client.functions.invoke(
        'log-connection',
        body: {'timezone': DateTime.now().timeZoneName},
      );
    } catch (_) {
      // best-effort : le journal de connexion ne doit jamais bloquer l'accès.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ThemeController.instance.removeListener(_onThemeChanged);
    _authSub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Le thème vit dans `ThemeController` (thème principal pour les visiteurs,
    // choix personnel une fois connecté). On s'y abonne ici pour que le
    // `MaterialApp` reprenne le nouveau `theme:` ; `_onThemeChanged` se charge
    // des pages déjà montées.
    return ValueListenableBuilder<AppPalette>(
      valueListenable: ThemeController.instance,
      builder: (context, _, _) => _buildApp(),
    );
  }

  Widget _buildApp() {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'HabitaFrance',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.current,
      // Délégués de `material_ui` (Material + Cupertino + Widgets) : les
      // anciens de `flutter_localizations` ne servent plus que les widgets
      // legacy, via [LegacyMaterialScope] ci-dessous.
      // + messages des validateurs de formulaire (« Ce champ ne peut pas être
      // vide »…) — sans ce délégué ils restaient toujours en anglais.
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: appSupportedLocales,
      // [LegacyMaterialScope] (sans `Material`) : thème + localisations pour
      // les paquets encore en `flutter/material` (sidebarx, printing,
      // flutter_markdown, flutter_map, dropdown_search, flutter_typeahead),
      // dans TOUTES les routes, dialogues et overlays. Il est sous le `Theme`
      // du `MaterialApp`, donc suit la palette courante (clair/sombre).
      builder: (context, child) => LegacyMaterialScope(
        material: false,
        child: ResponsiveBreakpoints.builder(
          child: child!,
          breakpoints: const [
            Breakpoint(start: 0, end: 450, name: MOBILE),
            Breakpoint(start: 451, end: 1024, name: TABLET),
            Breakpoint(start: 1025, end: 1920, name: DESKTOP),
            Breakpoint(start: 1921, end: double.infinity, name: '4K'),
          ],
        ),
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const HomePage(),
        '/profile': (context) => const AuthGate(),
        '/proprietaire': (context) => const ProprietaireProfilPage(),
        '/inscription-locataire': (context) => const CrierCompteLocatairePage(),
        '/inscription-proprietaire': (context) =>
            const CrierCompteProprietairePage(),
        '/completer-inscription': (context) =>
            const CompleterInscriptionPage(),
        '/reset-password': (context) => ResetPasswordPage(
          expired: ModalRoute.of(context)?.settings.arguments == 'expired',
        ),
        '/confirmation-locataire': (context) =>
            const ConfirmationLocatairePage(),
      },
      onGenerateRoute: (settings) {
        if (settings.name == '/chambre') {
          // `int` (cas courant) ou `ChambreRouteArgs` (reprise d'un contact).
          final args = ChambreRouteArgs.from(settings.arguments);
          if (args == null) return null;
          return MaterialPageRoute(
            builder: (_) => ChambreDetailPage(
              chambreId: args.chambreId,
              resumeContact: args.resumeContact,
            ),
          );
        }
        return null;
      },
    );
  }
}
