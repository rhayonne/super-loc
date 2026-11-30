// Contrato REAL do cliente Flutter contra o novo backend (E6): gateway + api +
// PostgREST + sandbox + Mailpit. NÃO faz parte da suíte normal (`test/`): exige a
// pilha de pé e variáveis de ambiente. Rode por `scripts/api/e6_contract.sh`.
//
//   PG_CONTRACT_URL            gateway (ex. http://127.0.0.1:54431)
//   PG_CONTRACT_ANON           JWT role=anon (público por construção)
//   PG_CONTRACT_MAILPIT        API do Mailpit (ex. http://127.0.0.1:54425/api/v1)
//   PG_CONTRACT_OWNER_EMAIL / _PASSWORD   proprietaire QA (invite-locataire)
//   PG_CONTRACT_EXISTING_EMAIL e-mail JÁ cadastrado (prova do signup neutro)
//
// Nunca imprime senha, token nem link: só nomes de passos e códigos de status.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:habitafrance/data/retry_after_tracker.dart';
import 'package:habitafrance/utils/auth_error.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

String _env(String k) {
  final v = Platform.environment[k];
  if (v == null || v.isEmpty) {
    fail('Variável $k ausente — use scripts/api/e6_contract.sh');
  }
  return v;
}

class _Mem implements GotrueAsyncStorage {
  final _m = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _m[key];
  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async =>
      _m[key] = value;
}

SupabaseClient _client(String url, String anon, {http.Client? httpClient}) =>
    SupabaseClient(
      url,
      anon,
      httpClient: httpClient,
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: _Mem(),
      ),
    );

/// Lê no Mailpit o link `?ott=&k=` do e-mail de [kind] para [email].
Future<AuthLink> _link(String mailpit, String email, String kind) async {
  final c = http.Client();
  try {
    for (var i = 0; i < 60; i++) {
      final r = await c.get(Uri.parse('$mailpit/search?query=to:$email'));
      final msgs = (jsonDecode(r.body)['messages'] as List);
      for (final m in msgs) {
        final one = await c.get(Uri.parse('$mailpit/message/${m['ID']}'));
        final text = jsonDecode(one.body)['Text'] as String;
        final mt = RegExp(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)').firstMatch(text);
        if (mt != null && mt.group(2) == kind) {
          return AuthLink(token: mt.group(1)!, rawKind: mt.group(2));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  } finally {
    c.close();
  }
  fail('e-mail k=$kind não chegou ao Mailpit');
}

/// Repete [f] enquanto responder 429 (espera o Retry-After, no máx. 65 s).
Future<T> _patient<T>(Future<T> Function() f) async {
  for (var i = 0; i < 3; i++) {
    try {
      return await f();
    } on PgAuthException catch (e) {
      if (e.statusCode != '429') rethrow;
      await Future<void>.delayed(
        Duration(seconds: (e.retryAfterSeconds ?? 61).clamp(1, 65)),
      );
    } on AuthApiException catch (e) {
      if (e.statusCode != '429') rethrow;
      await Future<void>.delayed(const Duration(seconds: 61));
    }
  }
  return f();
}

void main() {
  late String url, anon, mailpit;
  late PgAuthApi api;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  const senha = 'Sup3rSecret!e6a';
  const senha2 = 'Nova#SenhaE6-2';

  setUpAll(() {
    url = _env('PG_CONTRACT_URL');
    anon = _env('PG_CONTRACT_ANON');
    mailpit = _env('PG_CONTRACT_MAILPIT');
    api = PgAuthApi(baseUrl: url, anonKey: anon);
  });

  PgAuthFlow flowFor(SupabaseClient c, {void Function()? onFirstPassword}) =>
      PgAuthFlow(
        api: api,
        adoptSession: (r, a) async {
          await c.auth.setSession(r, accessToken: a);
        },
        currentAccessToken: () => c.auth.currentSession?.accessToken,
        afterFirstPassword: () async => onFirstPassword?.call(),
        refreshUser: () async {
          await c.auth.refreshSession();
        },
      );

  test('gateway : /health, /auth/v1/health, Storage exige o jeton (E8), '
      'Realtime = 501 claro', () async {
    expect((await http.get(Uri.parse('$url/health'))).statusCode, 200);
    expect((await http.get(Uri.parse('$url/auth/v1/health'))).statusCode, 200);
    // Storage existe desde a E8a : sem jeton → 401 (não mais o 501 « bientôt »).
    final st = await http.post(Uri.parse('$url/storage/v1/object/upload-url'));
    expect(st.statusCode, 401);
    // O Realtime só volta na E9.
    final rt = await http.get(Uri.parse('$url/realtime/v1/x'));
    expect(rt.statusCode, 501);
    expect(jsonDecode(rt.body)['error'], contains('bientôt'));
    print('OK  gateway');
  });

  test('visiteur (anon) lit PostgREST via /rest/v1 (RLS publique)', () async {
    final c = _client(url, anon);
    final rows = await c.from('Immeubles').select('id').limit(1);
    expect(rows, isA<List>());
    final types = await c.from('User_Types_Reference').select('code');
    expect((types as List).map((e) => e['code']), contains('locataire'));
    await c.dispose();
    print('OK  anon GET /rest/v1 (Immeubles, User_Types_Reference)');
  });

  test('signup NEUTRE: e-mail novo e e-mail já cadastrado respondem igual',
      () async {
    final novo = 'e6-neutro-$stamp@example.fr';
    final data = PgAuthApi.signupData(fullName: 'Neutro E6', typeCode: 'locataire');
    await api.signUp(email: novo, data: data);
    await api.signUp(email: _env('PG_CONTRACT_EXISTING_EMAIL'), data: data);
    // Nenhum dos dois deu exceção nem trouxe corpo útil: mesma resposta.
    print('OK  signUp neutro (novo × existente)');
  });

  test('CICLO: signUp → e-mail → redeem → password/set → login → REST (RLS) → '
      'function → senha errada 429 → change', () async {
    final email = 'e6-ciclo-$stamp@example.fr';
    final c = _client(url, anon);
    var notificou = 0;
    final flow = flowFor(c, onFirstPassword: () => notificou++);

    // 1. signUp sem senha
    await api.signUp(
      email: email,
      data: PgAuthApi.signupData(
        fullName: 'Ciclo E6',
        typeCode: 'locataire',
        phone: '+3361${stamp % 10000000}',
      ),
      redirectTo: 'http://localhost:44785/',
    );
    print('OK  1 signUp (sem senha)');

    // 2. antes de confirmar NINGUÉM entra (nem com a senha que escolheríamos)
    final semSenha = _client(url, anon);
    await expectLater(
      semSenha.auth.signInWithPassword(email: email, password: senha),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'invalid_credentials')),
    );
    await semSenha.dispose();
    print('OK  2 login antes da confirmação → invalid_credentials');

    // 3. e-mail no Mailpit → redeem (consumeAuthLink: URL limpa antes do POST)
    final link = await _link(mailpit, email, 'confirmation');
    final urlsLimpas = <Uri>[];
    final out = await consumeAuthLink(
      Uri.parse('http://localhost:44785/?ott=${link.token}&k=confirmation'),
      replaceUrl: urlsLimpas.add,
      redeem: flow.redeem,
    );
    expect(urlsLimpas.single.toString(), isNot(contains(link.token)));
    expect(out!.status, RedeemStatus.setupRequired);
    expect(c.auth.currentSession, isNull, reason: 'sessão LIMITADA não é adotada');
    print('OK  3 redeem(confirmation) → sessão limitada guardada em memória');

    // 3b. o mesmo jeton, de novo → otp_expired (e o app nem o repostaria: once())
    final dois = await flow.redeem(link);
    expect(dois.status, RedeemStatus.expired);
    print('OK  3b 2º redeem → otp_expired');

    // 4. password/set → sessão final adotada
    final r = await flow.completeFirstPassword(senha);
    expect(r.ok, isTrue, reason: r.message);
    expect(notificou, 1);
    expect(c.auth.currentSession, isNotNull);
    expect(c.auth.currentUser!.email, email);
    print('OK  4 password/set → setSession(sessão final)');

    // 5. leitura REST com RLS: o perfil (nasceu na confirmação) é MEU
    final me = await c.from('Users_Client').select('id,email,full_name').eq('id', c.auth.currentUser!.id);
    expect(me, hasLength(1));
    expect(me.first['email'], email);
    final outro = await c.from('Users_Client').select('id').neq('id', c.auth.currentUser!.id);
    expect(outro, isEmpty, reason: 'RLS: um locataire novo não lê outros perfis');
    print('OK  5 GET /rest/v1/Users_Client (só a própria linha)');

    // 6. functions.invoke com a sessão normal
    final fn = await c.functions.invoke('log-connection', body: {'timezone': 'CET'});
    expect(fn.status, 200);
    print('OK  6 functions.invoke(log-connection) → 200');

    // 7. login com a senha escolhida (outro cliente, httpClient com RetryAfter)
    final c2 = _client(url, anon, httpClient: RetryAfterClient());
    final l = await _patient(() => c2.auth.signInWithPassword(email: email, password: senha));
    expect(l.session, isNotNull);
    print('OK  7 login com a senha escolhida');

    // 8. senha errada ×2 seguidos → 1º invalid_credentials, 2º 429 « dans N s »
    String? msg1, msg2;
    try {
      await c2.auth.signInWithPassword(email: email, password: 'errada-errada-1');
    } catch (e) {
      msg1 = authErrorMessage(e);
    }
    try {
      await c2.auth.signInWithPassword(email: email, password: 'errada-errada-2');
    } catch (e) {
      msg2 = authErrorMessage(e);
    }
    expect(msg1, 'E-mail ou mot de passe incorrect.');
    expect(msg2, matches(RegExp(r'^Trop de tentatives, réessayez dans \d+ s\.$')));
    print('OK  8 senha errada → "$msg1" ; repetida logo → "$msg2"');
    await Future<void>.delayed(const Duration(seconds: 3)); // esgota o atraso

    // 9. changePassword (Mon Profil): atual errada ≠ certa, em UMA requisição
    final errada = await flow.changePassword(newPassword: senha2, currentPassword: 'nao-e-essa-1');
    expect(errada.message, 'Ancien mot de passe incorrect.');
    // Atraso progressivo também no /password/change: errar de novo logo em seguida
    // dá 429 (« réessayez dans N s »), e é o que o usuário vê.
    final logo = await flow.changePassword(newPassword: senha2, currentPassword: senha);
    expect(logo.message, matches(RegExp(r'^Trop de tentatives, réessayez dans \d+ s\.$')));
    await Future<void>.delayed(const Duration(seconds: 3));
    final certa = await flow.changePassword(newPassword: senha2, currentPassword: senha);
    expect(certa.ok, isTrue, reason: certa.message);
    print('OK  9 password/change (atual errada recusada; certa aceita)');

    await c.dispose();
    await c2.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('RECUPERAÇÃO: recover → redeem(recovery) → password/change sem senha '
      'atual → login', () async {
    final email = 'e6-recup-$stamp@example.fr';
    final c = _client(url, anon);
    final flow = flowFor(c);
    await api.signUp(
      email: email,
      data: PgAuthApi.signupData(fullName: 'Recup E6', typeCode: 'locataire'),
    );
    final conf = await _link(mailpit, email, 'confirmation');
    await flow.redeem(conf);
    expect((await flow.completeFirstPassword(senha)).ok, isTrue);
    await c.auth.signOut();

    // « Mot de passe oublié » — mesmo gotrue-dart que o app (resetPasswordForEmail)
    await _patient(() => c.auth.resetPasswordForEmail(
          email,
          redirectTo: PasswordService.recoveryRedirectUrl,
        ));
    final rec = await _link(mailpit, email, 'recovery');
    final out = await flow.redeem(rec);
    expect(out.status, RedeemStatus.signedIn);
    expect(out.kind, AuthLinkKind.recovery);
    expect(out.needsCompletion, isFalse);
    print('OK  redeem(recovery) → sessão normal adotada');

    final ch = await flow.changePassword(newPassword: senha2);
    expect(ch.ok, isTrue, reason: ch.message);
    await c.auth.signOut();
    final l = await _patient(() => c.auth.signInWithPassword(email: email, password: senha2));
    expect(l.session, isNotNull);
    print('OK  password/change sem senha atual (sessão de link) → login com a nova');
    await c.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('PROPRIETAIRE: notify-proprietaire só funciona DEPOIS do password/set '
      '(perfil nasce na confirmação)', () async {
    final email = 'e6-prop-$stamp@example.fr';
    final c = _client(url, anon);
    final flow = flowFor(c);
    await api.signUp(
      email: email,
      data: PgAuthApi.signupData(fullName: 'Prop E6 [x](http://evil)', typeCode: 'proprietaire'),
    );
    // Antes da confirmação não há perfil: a função responde no_recent_signup
    // (é por isso que o app NÃO a chama antes do password/set).
    final antes = await http.post(
      Uri.parse('$url/functions/v1/notify-proprietaire'),
      headers: {'content-type': 'application/json', 'apikey': anon},
      body: jsonEncode({'email': email}),
    );
    expect(jsonDecode(antes.body)['reason'], 'no_recent_signup');
    print('OK  notify-proprietaire ANTES da confirmação → no_recent_signup');

    await flow.redeem(await _link(mailpit, email, 'confirmation'));
    expect((await flow.completeFirstPassword(senha)).ok, isTrue);

    // O mesmo caminho de AuthService._afterFirstPassword: perfil + tipo.
    final row = await c
        .from('Users_Client')
        .select('*, User_Types_Reference!type_user_id(id, code, label, description)')
        .eq('id', c.auth.currentUser!.id)
        .maybeSingle();
    expect(row, isNotNull);
    expect((row!['User_Types_Reference'] as Map)['code'], 'proprietaire');
    expect(row['active'], isFalse, reason: 'proprietaire nasce inativo (aprovação)');

    final depois = await c.functions.invoke('notify-proprietaire', body: {
      'email': email,
      'note': 'Je gère 3 biens à Caen',
    });
    expect(depois.status, 200);
    expect((depois.data as Map)['sent'], isTrue, reason: '${depois.data}');
    print('OK  notify-proprietaire DEPOIS do password/set → sent:true (perfil inativo, tipo proprietaire)');
    await c.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('CONVITE: proprietaire convida (function) → redeem(invite) → '
      'password/change → needs_completion cai', () async {
    final owner = _client(url, anon);
    await owner.auth.signInWithPassword(
      email: _env('PG_CONTRACT_OWNER_EMAIL'),
      password: _env('PG_CONTRACT_OWNER_PASSWORD'),
    );
    final email = 'e6-convite-$stamp@example.fr';
    final res = await owner.functions.invoke('invite-locataire', body: {
      'fullName': 'Convidada E6',
      'email': email,
      'proprietaireId': owner.auth.currentUser!.id,
      'redirectTo': 'http://localhost:44785/',
    });
    expect(res.status, 200);
    expect((res.data as Map)['emailSent'], isTrue);
    print('OK  functions.invoke(invite-locataire) → 200, e-mail enviado');
    await owner.auth.signOut();

    final c = _client(url, anon);
    final flow = flowFor(c);
    final link = await _link(mailpit, email, 'invite');
    final out = await flow.redeem(link);
    expect(out.status, RedeemStatus.signedIn);
    expect(out.kind, AuthLinkKind.invite);
    expect(out.needsCompletion, isTrue);
    expect(c.auth.currentUser!.userMetadata?['needs_completion'], isTrue);
    print('OK  redeem(invite) → needs_completion=true');

    final r = await flow.changePassword(newPassword: senha);
    expect(r.ok, isTrue, reason: r.message);
    expect(c.auth.currentUser!.userMetadata?['needs_completion'], isNot(true),
        reason: 'refreshUser deve trazer o flag baixado pelo servidor');
    print('OK  password/change (convite) → needs_completion=false na sessão');
    await c.dispose();
    await owner.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
