import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:habitafrance/data/models/profile_visibility.dart';
import 'package:habitafrance/data/pending_signup_note.dart';
import 'package:habitafrance/data/models/theme_ref.dart';
import 'package:habitafrance/data/models/users_client.dart';
import 'package:habitafrance/theme/theme_controller.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Resultado tratado de uma tentativa de login.
/// Ou `response` (sucesso) ou `errorMessage` (mensagem FR pronta p/ exibir).
class SignInResult {
  final AuthResponse? response;
  final String? errorMessage;

  const SignInResult.success(this.response) : errorMessage = null;
  const SignInResult.failure(this.errorMessage) : response = null;

  bool get isSuccess => response != null;
}

/// Camada fina sobre `Supabase.auth` + tabela `Users_Client`.
/// Centraliza login, cadastro e leitura do perfil.
class AuthService {
  AuthService._();

  static final SupabaseClient _client = Supabase.instance.client;
  static const String _profileTable = 'Users_Client';

  static String get _redirectTo => dotenv.get(
    'URL_EMAIL_CONFIRMATION',
    fallback: 'http://localhost:44785/confirmation-locataire',
  );

  static User? get currentUser => _client.auth.currentUser;

  static Stream<AuthState> get onAuthStateChange =>
      _client.auth.onAuthStateChange;

  static bool get isLoggedIn => currentUser != null;

  /// Login por email/senha. **Único** serviço de login do app (usado pelo
  /// pop-up [LoginCard]). **Nunca lança** e nunca deixa um erro "não capturado".
  ///
  /// O gotrue lança `AuthApiException` num 400 (credenciais inválidas). Em
  /// Flutter web (DDC), conforme o contexto de chamada (ex.: tecla Entrée → o
  /// rebuild do `unfocus`), esse erro pode ser **desviado para a zona como
  /// erro não capturado** em vez de cair no `.catchError` — e então o DevTools
  /// **pausa no `throw`** (errors.dart) e parece que o app travou.
  ///
  /// Por isso envolvemos a chamada num `runZonedGuarded` **local** (não em torno
  /// de `runApp`, logo sem "Zone mismatch"): ele captura tanto o erro normal
  /// (try/catch) quanto qualquer erro desviado para a zona. Resultado: o erro é
  /// **sempre** interceptado → o debugger não pausa mais nele, e o spinner
  /// nunca fica preso. Um `Completer` garante resolução única e o `.timeout` é
  /// a última rede.
  static Future<SignInResult> signIn({
    required String email,
    required String password,
  }) {
    debugPrint('[login] tentative de connexion');
    final completer = Completer<SignInResult>();

    void finish(SignInResult result) {
      if (!completer.isCompleted) completer.complete(result);
    }

    void logError(String origine, Object e) {
      debugPrint('[login] ÉCHEC ($origine) — erreur Supabase capturée:');
      debugPrint('  type:    ${e.runtimeType}');
      debugPrint('  détail:  $e');
      if (e is AuthException) {
        debugPrint('  code:    ${e.code}');
        debugPrint('  status:  ${e.statusCode}');
        debugPrint('  message: ${e.message}');
      }
    }

    runZonedGuarded(
      () {
        _client.auth
            .signInWithPassword(email: email, password: password)
            .then((res) {
              // ⚠️ Ne JAMAIS loguer la session complète ni l'email : la session
              // contient l'access_token/refresh_token (vol de session via un
              // simple copier-coller de console) et l'email est une PII.
              debugPrint('[login] SUCCÈS — user: ${res.user?.id}');
              finish(SignInResult.success(res));
            })
            .catchError((Object e) {
              logError('catchError', e);
              finish(SignInResult.failure(authErrorMessage(e)));
            });
      },
      // Erreur détournée vers la zone (cas DDC) : on l'intercepte ici pour
      // qu'elle ne soit JAMAIS "non interceptée".
      (e, st) {
        logError('zone', e);
        finish(SignInResult.failure(authErrorMessage(e)));
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        debugPrint('[login] TIMEOUT — la requête n\'a pas répondu à temps');
        return SignInResult.failure(
          'La connexion a expiré. Vérifiez vos identifiants et votre '
          'connexion, puis réessayez.',
        );
      },
    );
  }

  /// Cadastro.
  ///
  /// **Supabase (local/online/cloud)** : `gotrue signUp` com [password] (o
  /// trigger `on_auth_user_created` cria a linha em `Users_Client`; não
  /// inserimos aqui — o cliente ainda é `anon` antes da confirmação).
  ///
  /// **Novo backend (`pg`)** : POST HTTP direto a `/auth/v1/signup` SÓ com
  /// e-mail + metadados da lista branca — a senha só nasce depois da
  /// confirmação do e-mail (`password/set`, E4c). O `signUp` do gotrue-dart
  /// exige uma senha e por isso nem é usado. A resposta é neutra (igual com
  /// e-mail novo ou já cadastrado) e **sem sessão**: o retorno tem
  /// `session == null`, e as telas mostram « vérifiez votre e-mail ».
  /// [note] (proprietaire) espera aqui, no aparelho, até o `password/set`
  /// (ver [PendingSignupNote]).
  static Future<AuthResponse> signUp({
    required String email,
    String? password,
    required UserType type,
    String? fullName,
    String? phone,
    int? age,
    DateTime? dateOfBirth,
    String? note,
  }) async {
    if (EnvConfig.usesOwnBackend) {
      await PgAuthApi.fromEnv.signUp(
        email: email,
        data: PgAuthApi.signupData(
          fullName: fullName ?? '',
          typeCode: type.raw,
          phone: phone,
          age: age,
          dateOfBirth: dateOfBirth,
        ),
        redirectTo: _redirectTo,
      );
      if (type == UserType.proprietaire) {
        await PendingSignupNote.save(email, note);
      }
      return AuthResponse();
    }
    if (password == null) {
      throw ArgumentError.value(password, 'password', 'requis sur Supabase');
    }
    final data = <String, dynamic>{
      'full_name': fullName,
      'type_code': type.raw,
    };
    if (phone != null && phone.isNotEmpty) data['phone'] = phone;
    if (age != null) data['age'] = age;
    if (dateOfBirth != null) {
      data['date_of_birth'] = dateOfBirth.toIso8601String().substring(0, 10);
    }
    return _client.auth.signUp(
      email: email,
      password: password,
      data: data,
      emailRedirectTo: _redirectTo,
    );
  }

  // ── Novo backend (`pg`) : links ?ott=&k= e primeira senha ──────────────────

  static PgAuthFlow? _pgFlow;

  /// Parcours d'auth du nouveau backend, câblé sur le client gotrue courant.
  static PgAuthFlow get pgFlow => _pgFlow ??= PgAuthFlow(
    api: PgAuthApi.fromEnv,
    adoptSession: (refresh, access) async {
      await _client.auth.setSession(refresh, accessToken: access);
    },
    currentAccessToken: () => _client.auth.currentSession?.accessToken,
    afterFirstPassword: _afterFirstPassword,
    refreshUser: () async {
      await _client.auth.refreshSession();
    },
  );

  /// Échange le jeton d'un lien e-mail (`POST /auth/v1/redeem`) — **une seule
  /// fois** par jeton (un 2e POST répondrait `otp_expired` et afficherait à
  /// tort « lien expiré »). Voir [PgAuthFlow.redeem].
  static Future<RedeemOutcome> redeemLink(AuthLink link) =>
      pgFlow.redeem(link);

  /// Après `password/set` : la session finale est en place. Pour un
  /// **proprietaire** seulement, prévient l'administrateur (e-mail
  /// `notify-proprietaire`). À ce moment le profil existe (né à la confirmation)
  /// et la règle « compte créé il y a < 15 min » est satisfaite ; **avant**
  /// `password/set` l'appel n'aurait aucun effet (pas de profil) et n'est donc
  /// pas fait. Best-effort : [PgAuthFlow] ignore toute erreur d'ici.
  static Future<void> _afterFirstPassword() async {
    final profile = await loadCurrentProfile();
    if (profile?.typeUserRef?.userType != UserType.proprietaire) return;
    final note = await PendingSignupNote.take(profile!.email);
    await notifyProprietaireRegistration(email: profile.email, note: note);
  }

  /// Desconecta em TODOS os dispositivos e invalida o refresh token no servidor.
  /// `SignOutScope.global` revoga a sessão server-side — mesmo que outra pessoa
  /// tenha copiado o refresh token, ele se torna inválido imediatamente.
  ///
  /// [timedOut] : a saída NÃO foi pedida pela pessoa (inatividade —
  /// `SessionGuard`). O GoTrue a classifica como `userInitiated` ; este flag
  /// permite a `MyApp` avisar « Votre session a expiré » em vez de devolver a
  /// pessoa à accueil sem explicação. Um logout voluntário nunca o ativa.
  static Future<void> signOut({bool timedOut = false}) {
    if (timedOut) _timedOutSignOut = true;
    _pgFlow?.clearPendingSetup();
    return _client.auth.signOut(scope: SignOutScope.global);
  }

  static bool _timedOutSignOut = false;

  /// Lê **e zera** o flag de saída por inatividade (ver [signOut]).
  static bool consumeTimedOutSignOut() {
    final v = _timedOutSignOut;
    _timedOutSignOut = false;
    return v;
  }

  static Future<void> deleteAccount() async {
    final res = await _client.functions.invoke('delete-account');
    final data = res.data;
    if (data is Map && data['error'] != null) {
      throw Exception(data['error'] as String);
    }
  }

  /// Notifica o admin sobre novo cadastro de proprietaire.
  /// Falha silenciosamente — não bloqueia o fluxo principal.
  ///
  /// Só `email` e `note` vão para o servidor: o **nome e o telefone são
  /// relidos de `Users_Client`** pela edge function (service role). Enviá-los
  /// daqui não teria efeito e daria a falsa impressão de que o conteúdo do
  /// e-mail vem do cliente — foi essa confiança que permitia injetar HTML na
  /// caixa do administrador. Os parâmetros continuam aceites (opcionais) para
  /// não quebrar chamadores antigos, mas são **ignorados**.
  static Future<void> notifyProprietaireRegistration({
    required String email,
    String? fullName,
    String? phone,
    String? note,
  }) async {
    try {
      await _client.functions.invoke(
        'notify-proprietaire',
        body: {
          'email': email,
          if (note != null && note.isNotEmpty) 'note': note,
        },
      );
    } catch (_) {
      // Notificação é best-effort.
    }
  }

  /// Atualiza campos editáveis do perfil na tabela Users_Client.
  static Future<void> updateProfile({
    String? fullName,
    String? phone,
    int? age,
    DateTime? dateOfBirth,
  }) async {
    final user = currentUser;
    if (user == null) return;
    final updates = <String, dynamic>{};
    if (fullName != null) updates['full_name'] = fullName;
    if (phone != null) updates['phone'] = phone;
    if (age != null) updates['age'] = age;
    if (dateOfBirth != null) {
      updates['date_of_birth'] = dateOfBirth.toIso8601String().substring(0, 10);
    }
    if (updates.isEmpty) return;
    await _client.from(_profileTable).update(updates).eq('id', user.id);
  }

  /// Enregistre le domicile de l'utilisateur (`adresse`, `code_postal`,
  /// `ville`), imprimé dans le bail. Une valeur vide efface la colonne (null).
  ///
  /// Ne touche qu'à ces trois colonnes : le trigger `guard_users_client_columns`
  /// laisse l'adresse modifiable par son titulaire, et par lui seul.
  /// Lève si l'écriture échoue (ex. schéma sans la migration
  /// `20261116030000_users_client_adresse`) — l'écran le signale.
  static Future<void> updateAdresse({
    required String? adresse,
    String? codePostal,
    String? ville,
  }) async {
    final user = currentUser;
    if (user == null) return;
    String? clean(String? v) {
      final t = v?.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    await _client.from(_profileTable).update({
      'adresse': clean(adresse),
      'code_postal': clean(codePostal),
      'ville': clean(ville),
    }).eq('id', user.id);
  }

  /// Enregistre les champs que l'utilisateur accepte de montrer à l'autre
  /// partie (`Users_Client.profile_visibility`).
  ///
  /// Lève si l'écriture échoue : un choix de confidentialité perdu en silence
  /// ferait croire à l'utilisateur qu'un champ est masqué alors qu'il ne l'est
  /// pas. **Rétro-compat** : sur une base sans la migration
  /// `20260815174659_users_client_profile_visibility`, l'appel échoue
  /// explicitement (colonne inconnue) — l'écran le signale.
  static Future<void> updateProfileVisibility(
    ProfileVisibility visibility,
  ) async {
    final user = currentUser;
    if (user == null) return;
    await _client
        .from(_profileTable)
        .update({'profile_visibility': visibility.toJson()})
        .eq('id', user.id);
  }

  /// Carrega o perfil atual incluindo o join com User_Types_Reference.
  static Future<UsersClient?> loadCurrentProfile() async {
    final user = currentUser;
    if (user == null) return null;
    final row = await _client
        .from(_profileTable)
        .select(
          '*, User_Types_Reference!type_user_id(id, code, label, description)',
        )
        .eq('id', user.id)
        .maybeSingle();
    if (row == null) return null;
    return UsersClient.fromJson(row);
  }

  // ── Thème choisi par l'utilisateur ────────────────────────────────────────
  // La préférence vit en base (`Users_Client.theme_preference`) pour suivre la
  // personne d'un appareil à l'autre. Le `ThemeController` ne connaît que la
  // valeur courante ; la persistance est ici, dans la couche données.

  /// Applique le thème enregistré de l'utilisateur connecté. Appelé à la
  /// connexion. Son choix l'emporte sur le thème principal ; s'il n'a rien
  /// choisi (ou si son thème a été désactivé depuis), il voit le principal.
  /// Best-effort : si la lecture échoue, on garde le thème courant plutôt que
  /// de bloquer l'ouverture de session.
  ///
  /// **Cas du thème choisi juste avant de se connecter** (typiquement : le
  /// bouton clair/sombre depuis l'accueil public). Ce choix-là a été fait
  /// sciemment, il y a quelques secondes ; il doit devenir la préférence du
  /// compte, et non être écrasé par ce que le compte contenait avant. C'est ce
  /// qui fait qu'on ne « perd » pas le thème sombre en se connectant.
  static Future<void> loadThemePreference() async {
    final user = currentUser;
    if (user == null) return;
    final pending = ThemeController.instance.takePendingAccountWrite();
    if (pending != null) {
      // Déjà appliqué à l'écran : il ne reste qu'à l'attacher au compte.
      try {
        await _client
            .from(_profileTable)
            .update({'theme_preference': pending})
            .eq('id', user.id);
      } catch (_) {
        // Le thème reste bon sur cet appareil ; il ne suivra simplement pas
        // sur un autre. Pas de quoi interrompre l'ouverture de session.
      }
      return;
    }
    try {
      final row = await _client
          .from(_profileTable)
          .select('theme_preference')
          .eq('id', user.id)
          .maybeSingle();
      await ThemeController.instance.applyUserPreference(
        row?['theme_preference'] as String?,
      );
    } catch (_) {
      // Thème = confort, pas une donnée critique : on n'interrompt rien.
    }
  }

  /// Enregistre le thème choisi et l'applique immédiatement.
  /// Lève si l'écriture échoue, pour que l'écran puisse le dire à
  /// l'utilisateur (sinon son choix serait perdu au prochain démarrage sans
  /// qu'il le sache).
  ///
  /// Le choix est aussi retenu **sur l'appareil** : sans compte, c'est la seule
  /// mémoire disponible ; avec un compte, ça évite un clignotement de thème au
  /// démarrage suivant, avant que la préférence du compte soit lue.
  static Future<void> saveThemePreference(ThemeRef theme) async {
    final user = currentUser;
    await ThemeController.instance.choose(theme, signedIn: user != null);
    if (user == null) return;
    await _client
        .from(_profileTable)
        .update({'theme_preference': theme.code})
        .eq('id', user.id);
  }
}
