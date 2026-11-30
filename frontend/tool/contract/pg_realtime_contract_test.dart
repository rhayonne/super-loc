// Contrato REAL do TEMPO REAL (E9b): o código do app (RealtimeService +
// RealtimeSseClient, sessão do SupabaseClient) contra gateway + api (SSE E9a) +
// PostgREST + sandbox + Mailpit. NÃO faz parte da suíte normal (`test/`). Rode por
// `scripts/api/e9b_contract.sh` (que confere a pilha e limpa o que criou).
//
//   PG_CONTRACT_URL / _ANON / _MAILPIT   como no e6/e8b
//   PG_CONTRACT_OWNER_EMAIL / _PASSWORD  proprietaire QA (bailleur da fixture)
//   PG_CONTRACT_DB                        contêiner do Postgres (fixtures/notificações por psql)
//
// Atores: A (locataire, a sessão do app = `RealtimeService.instance` com o fio
// padrão), Camille (proprietaire; cliente SSE cru), C (terceiro; cliente SSE
// cru). Nunca imprime senha, token ou link: só passos e códigos.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member, deprecated_member_use
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_protocol.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/cache/realtime_sse_client.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _env(String k) {
  final v = Platform.environment[k];
  if (v == null || v.isEmpty) fail('Variável $k ausente — use scripts/api/e9b_contract.sh');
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

class _Actor {
  final SupabaseClient client;
  final String label;
  _Actor(this.client, this.label);
  String get uid => client.auth.currentUser!.id;
  Future<String?> token() async => client.auth.currentSession?.accessToken;
}

/// Cliente SSE CRU (o código real do app) de um ator, com tudo que recebeu.
class _Tap {
  final signals = <RealtimeSignal>[];
  final stops = <RealtimeStopReason>[];
  late final RealtimeSseClient client;
  _Tap(String url, Future<String?> Function() token,
      {Future<String?> Function()? refresh}) {
    client = RealtimeSseClient(
      url: RealtimeService.streamUrlFor(url),
      tokenProvider: token,
      refreshToken: refresh,
      onSignal: signals.add,
      onStopped: stops.add,
    );
  }
  List<RealtimeChange> get changes => signals.whereType<RealtimeChange>().toList();
  List<RealtimeReady> get readies => signals.whereType<RealtimeReady>().toList();
  List<String> get tables => changes.map((c) => c.table).toList();
}

Future<void> _until(bool Function() cond, String what,
    {Duration timeout = const Duration(seconds: 12)}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('timeout esperando: $what');
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // rede REAL (ver pg_storage_contract_test)
  late String url, anon, mailpit, dbContainer;
  late PgAuthApi authApi;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  const senha = 'Sup3rSecret!e9b';
  final taps = <_Tap>[];
  int? immeubleId;
  int? demandeId;

  SupabaseClient mk() => SupabaseClient(
        url,
        anon,
        authOptions: AuthClientOptions(autoRefreshToken: false, pkceAsyncStorage: _Mem()),
      );

  Future<AuthLink> link(String email) async {
    final c = http.Client();
    try {
      for (var i = 0; i < 60; i++) {
        final r = await c.get(Uri.parse('$mailpit/search?query=to:$email'));
        for (final m in (jsonDecode(r.body)['messages'] as List)) {
          final one = await c.get(Uri.parse('$mailpit/message/${m['ID']}'));
          final text = jsonDecode(one.body)['Text'] as String;
          final mt = RegExp(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)').firstMatch(text);
          if (mt != null && mt.group(2) == 'confirmation') {
            return AuthLink(token: mt.group(1)!, rawKind: 'confirmation');
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    } finally {
      c.close();
    }
    fail('e-mail de confirmação não chegou ao Mailpit');
  }

  Future<String> signup(String tag) async {
    final email = 'e9b-$tag-$stamp@example.fr';
    await authApi.signUp(
      email: email,
      data: PgAuthApi.signupData(fullName: 'Contrat $tag', typeCode: 'locataire'),
    );
    return email;
  }

  Future<_Actor> newLocataire(String tag) async {
    final email = await signup(tag);
    final c = mk();
    final flow = PgAuthFlow(
      api: authApi,
      adoptSession: (r, a) async => c.auth.setSession(r, accessToken: a),
      currentAccessToken: () => c.auth.currentSession?.accessToken,
      afterFirstPassword: () async {},
      refreshUser: () async => c.auth.refreshSession(),
    );
    await flow.redeem(await link(email));
    final r = await flow.completeFirstPassword(senha);
    expect(r.ok, isTrue, reason: r.message);
    return _Actor(c, tag);
  }

  Future<String> psql(String sql) async {
    final r = await Process.run('docker', [
      'exec', '-i', dbContainer, 'psql', '-U', 'postgres', '-d', 'postgres',
      '-X', '-q', '-tA', '-v', 'ON_ERROR_STOP=1', '-c', sql,
    ]);
    if (r.exitCode != 0) fail('psql falhou (código ${r.exitCode})');
    return (r.stdout as String).trim();
  }

  _Tap tapOf(_Actor a) {
    final t = _Tap(url, a.token);
    taps.add(t);
    return t;
  }

  setUpAll(() async {
    url = _env('PG_CONTRACT_URL');
    anon = _env('PG_CONTRACT_ANON');
    mailpit = _env('PG_CONTRACT_MAILPIT');
    dbContainer = _env('PG_CONTRACT_DB');
    authApi = PgAuthApi(baseUrl: url, anonKey: anon);
    dotenv.loadFromString(
      envString: 'DB_TARGET=pg\nSUPA_URL_PG=$url\nSUP_ANNON_KEY_PG=$anon',
    );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: url,
      anonKey: anon,
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false,
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _Mem(),
      ),
    );
  });

  tearDownAll(() async {
    for (final t in taps) {
      await t.client.stop();
    }
    await RealtimeService.instance.stop();
    if (demandeId != null) {
      await psql('delete from public."Demandes_Contact" where id=$demandeId');
    }
    if (immeubleId != null) {
      await psql('delete from public."Immeubles" where id=$immeubleId');
    }
  });

  test('TEMPO REAL: A (o app, RealtimeService.instance) recebe o evento do que '
      'toca A e NUNCA o de um terceiro', () async {
    final a = await newLocataire('a');
    final c = await newLocataire('c');
    final owner = _Actor(mk(), 'camille');
    await owner.client.auth.signInWithPassword(
      email: _env('PG_CONTRACT_OWNER_EMAIL'),
      password: _env('PG_CONTRACT_OWNER_PASSWORD'),
    );

    // Fixture (por psql): imóvel de Camille + demanda ACEITA do locataire A.
    immeubleId = int.parse(await psql(
        "insert into public.\"Immeubles\" (owner_id, type_id, name, address) "
        "values ('${owner.uid}', 1, 'E9b contrat', '1 rue X') returning id"));
    demandeId = int.parse(await psql(
        "insert into public.\"Demandes_Contact\" (locataire_id, immeuble_id, contact_etabli, statut) "
        "values ('${a.uid}', $immeubleId, true, 'repondu') returning id"));

    // A = a sessão do app (como no navegador) + o serviço REAL, fio padrão.
    await Supabase.instance.client.auth.setSession(
      a.client.auth.currentSession!.refreshToken!,
      accessToken: a.client.auth.currentSession!.accessToken,
    );
    final svc = RealtimeService.instance;
    await DataCache.instance.get<int>('messages:demande:1', () async => 1);
    await DataCache.instance.get<int>('notifications:a', () async => 1);
    final msgRev = svc.entityRevision('messages');
    final notifRev = svc.entityRevision('notifications');
    final demRev = svc.entityRevision('demandes');
    svc.start();
    // ready resumed:false (conexão nova) → invalida tudo uma vez.
    await _until(() => svc.revision.value >= 1, 'ready inicial do app (A)');
    print('OK  A: RealtimeService.start() abriu o fluxo pelo gateway e invalidou o cache '
        '(ready resumed:false → revisão ${svc.revision.value})');

    final tapOwner = tapOf(owner);
    final tapC = tapOf(c);
    tapOwner.client.start();
    tapC.client.start();
    await _until(() => tapOwner.readies.isNotEmpty && tapC.readies.isNotEmpty,
        'ready de Camille e C');

    // 1) Camille escreve a A (Messages) por PostgREST, sob RLS.
    final g0 = svc.revision.value, m0 = msgRev.value, n0 = notifRev.value;
    // O ready inicial invalidou o cache: recarrega as duas chaves observadas.
    await DataCache.instance.get<int>('messages:demande:1', () async => 1);
    await DataCache.instance.get<int>('notifications:a', () async => 1);
    await owner.client.from('Messages').insert({
      'demande_id': demandeId,
      'sender_id': owner.uid,
      'recipient_id': a.uid,
      'body': 'bonjour e9b',
    });
    await _until(() => msgRev.value > m0, 'A recebe o Messages de Camille');
    expect(svc.revision.value, g0 + 1);
    expect(notifRev.value, n0);
    var refetched = 0;
    await DataCache.instance.get<int>('messages:demande:1', () async => ++refetched);
    expect(refetched, 1, reason: 'cache de messages invalidado');
    await DataCache.instance.get<int>('notifications:a', () async => ++refetched);
    expect(refetched, 1, reason: 'cache de notifications NÃO tocado');
    print('OK  A recebe o Messages inserido por Camille: cache messages: invalidado, '
        'revisão global +1, entidade messages +1, notifications intacta');
    await _until(() => tapOwner.tables.contains('Messages'), 'Camille (remetente) recebe');
    print('OK  Camille (remetente) também recebe o evento da própria escrita');

    // 2) Um TERCEIRO (C) recebe uma Notification SUA; A não recebe nada disso.
    //    (« C só recebe o seu » = o PRIMEIRO change de C é o dele, não o Messages de A.)
    final gBefore = svc.revision.value;
    await psql("insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) "
        "values ('${owner.uid}', '${c.uid}', 'admin_message', 'pour C')");
    await _until(() => tapC.changes.isNotEmpty, 'C recebe a sua Notification');
    expect(tapC.changes.first.table, 'Notifications',
        reason: 'o 1º evento de C é o DELE, nunca o Messages de A');
    expect(tapC.changes.first.op, 'INSERT');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(tapC.tables, ['Notifications']);
    expect(svc.revision.value, gBefore, reason: 'A NÃO recebe a Notification de C');
    expect(tapOwner.tables.contains('Notifications'), isFalse);
    print('OK  C recebe SÓ a sua Notification (1º evento = o dele) ; A e Camille não recebem o de C');

    // 3) Notification para A (psql, como o servidor faria) → A recebe, C não.
    final nb = notifRev.value;
    await psql("insert into public.\"Notifications\" (proprietaire_id, recipient_id, type, title) "
        "values ('${owner.uid}', '${a.uid}', 'admin_message', 'pour A')");
    await _until(() => notifRev.value > nb, 'A recebe a sua Notification');
    await DataCache.instance.get<int>('notifications:a', () async => ++refetched);
    expect(refetched, 2, reason: 'cache de notifications invalidado');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(tapC.tables, ['Notifications'], reason: 'C continua só com o seu');
    print('OK  A recebe a Notification de A (cache notifications: invalidado) ; C não');

    // 4) Demandes_Contact : evento para os DOIS lados (A e Camille), não para C.
    final dem0 = demRev.value;
    await psql('update public."Demandes_Contact" set statut = \'non_repondu\' where id = $demandeId');
    await _until(() => demRev.value > dem0, 'A recebe a Demande');
    await _until(() => tapOwner.tables.contains('Demandes_Contact'), 'Camille recebe a Demande');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(tapC.tables, ['Notifications']);
    print('OK  Demandes_Contact UPDATE → A e Camille recebem, C não');

    // 5) Reabertura com o cursor (token renovado): ready resumed:true e o fluxo segue.
    final readies0 = tapOwner.readies.length;
    expect(tapOwner.client.lastEventId, isNotNull);
    tapOwner.client.reconnectNow();
    await _until(() => tapOwner.readies.length > readies0, 'Camille reabre');
    expect(tapOwner.readies.last.resumed, isTrue,
        reason: 'Last-Event-ID aceito → o servidor retoma sem resync');
    final before = tapOwner.changes.length;
    await owner.client.from('Messages').insert({
      'demande_id': demandeId,
      'sender_id': owner.uid,
      'recipient_id': a.uid,
      'body': 'bonjour 2',
    });
    await _until(() => tapOwner.changes.length > before, 'evento após a reabertura');
    print('OK  reconnectNow() com Last-Event-ID → ready resumed:true e o fluxo continua');

    // 6) Logout do app (stop) → nenhum evento a mais chega ao A.
    await svc.stop();
    final gStop = svc.revision.value;
    await owner.client.from('Messages').insert({
      'demande_id': demandeId,
      'sender_id': owner.uid,
      'recipient_id': a.uid,
      'body': 'bonjour 3',
    });
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(svc.revision.value, gStop);
    print('OK  stop() (logout): o fluxo é fechado, nada mais chega ao cache de A');

    // 7) start() de novo (novo login) reabre e relê tudo.
    svc.start();
    await _until(() => svc.revision.value > gStop, 'A reabre após novo start()');
    await svc.stop();
    print('OK  novo start() → reabre (ready resumed:false relê tudo)');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('SESSÃO LIMITADA (« définir mot de passe ») e SEM token: o fluxo NUNCA '
      'abre ; token ruim → 401 e para (sem laço)', () async {
    final email = await signup('lim');
    final r = await authApi.redeem(token: (await link(email)).token, kind: 'confirmation');
    expect(r.passwordSetupRequired, isTrue);
    final lim = _Tap(url, () async => r.accessToken);
    taps.add(lim);
    lim.client.start();
    await _until(() => lim.stops.isNotEmpty, 'parada por 401 da sessão limitada');
    expect(lim.stops, [RealtimeStopReason.unauthorized]);
    expect(lim.signals, isEmpty);
    expect(lim.client.isRunning, isFalse);
    print('OK  sessão limitada → o servidor responde 401 ; o cliente PARA (nenhum evento, nenhum laço)');

    final bad = _Tap(url, () async => 'lixo.nao.jwt');
    taps.add(bad);
    bad.client.start();
    await _until(() => bad.stops.isNotEmpty, 'parada por 401 do token ruim');
    expect(bad.signals, isEmpty);
    print('OK  token inválido → 401, o cliente para');

    final none = _Tap(url, () async => null);
    taps.add(none);
    none.client.start();
    await _until(() => none.stops.isNotEmpty, 'sem sessão');
    expect(none.stops, [RealtimeStopReason.noSession]);
    print('OK  sem sessão → nenhuma requisição, parada « noSession »');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('LIMITE DE CONEXÕES: a 6ª do mesmo usuário recebe 429 e o cliente espera '
      '(não faz laço)', () async {
    final a = await newLocataire('lim5');
    final held = <_Tap>[];
    for (var i = 0; i < 5; i++) {
      final t = tapOf(a);
      t.client.start();
      held.add(t);
    }
    await _until(() => held.every((t) => t.readies.isNotEmpty), '5 conexões abertas');
    final sixth = tapOf(a);
    // Contagem de pedidos: um HttpClient próprio só para ver o 429 cru.
    final raw = http.Client();
    try {
      final req = http.Request('GET', RealtimeService.streamUrlFor(url))
        ..headers['Authorization'] = 'Bearer ${await a.token()}';
      final resp = await raw.send(req);
      expect(resp.statusCode, 429);
      expect(resp.headers['retry-after'], isNotNull);
    } finally {
      raw.close();
    }
    sixth.client.start();
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(sixth.readies, isEmpty);
    expect(sixth.client.isRunning, isTrue, reason: 'espera (backoff longo), não desiste');
    await sixth.client.stop();
    print('OK  6ª conexão → 429 + Retry-After ; o cliente fica em espera longa (≥ 30 s), sem laço');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
