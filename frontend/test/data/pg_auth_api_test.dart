import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contrat HTTP direto com o backend Java (`/auth/v1/*`) — SEM rede: `MockClient`.
/// O contrato real (gateway + sandbox) é exercido por `tool/contract/pg_contract_test.dart`.
void main() {
  const base = 'http://gw.test';
  const anon = 'anon-publica';

  late List<http.Request> vistos;

  PgAuthApi api(http.Response Function(http.Request) resp) {
    vistos = [];
    return PgAuthApi(
      baseUrl: '$base/',
      anonKey: anon,
      client: MockClient((rq) async {
        vistos.add(rq);
        return resp(rq);
      }),
    );
  }

  http.Response json(int status, Object body, {Map<String, String>? headers}) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json', ...?headers},
      );

  group('signupData — lista branca de metadados', () {
    test('só full_name, phone, date_of_birth, age, type_code', () {
      final d = PgAuthApi.signupData(
        fullName: 'Léa Martin',
        typeCode: 'locataire',
        phone: '+33612345678',
        age: 30,
        dateOfBirth: DateTime(1996, 3, 7),
      );
      expect(d, {
        'full_name': 'Léa Martin',
        'type_code': 'locataire',
        'phone': '+33612345678',
        'age': 30,
        'date_of_birth': '1996-03-07',
      });
    });

    test('campos vazios não são enviados', () {
      final d = PgAuthApi.signupData(
        fullName: 'X',
        typeCode: 'proprietaire',
        phone: '',
      );
      expect(d.keys, unorderedEquals(['full_name', 'type_code']));
    });
  });

  group('signUp', () {
    test('POST /auth/v1/signup só com e-mail + data (NUNCA senha)', () async {
      final a = api((_) => json(200, {'id': 'x', 'email': 'a@b.fr'}));
      await a.signUp(
        email: 'a@b.fr',
        data: PgAuthApi.signupData(fullName: 'A', typeCode: 'locataire'),
        redirectTo: 'http://localhost:44785/',
      );
      final rq = vistos.single;
      expect(rq.method, 'POST');
      expect(rq.url.path, '/auth/v1/signup');
      expect(rq.url.queryParameters['redirect_to'], 'http://localhost:44785/');
      final body = jsonDecode(rq.body) as Map<String, dynamic>;
      expect(body.keys, unorderedEquals(['email', 'data']));
      expect(body.containsKey('password'), isFalse);
      expect(rq.headers['apikey'], anon);
      expect(rq.headers['Authorization'], 'Bearer $anon');
      expect(rq.headers['X-Supabase-Api-Version'], '2024-01-01');
    });

    test('resposta neutra: nunca lê o corpo (não vaza se o e-mail existia)',
        () async {
      final a = api((_) => json(200, {'id': 'aleatorio'}));
      await a.signUp(email: 'a@b.fr', data: const {});
      // nenhuma exceção, nenhum retorno a interpretar
    });

    test('429 carrega o Retry-After', () async {
      final a = api(
        (_) => json(
          429,
          {'code': 'over_email_send_rate_limit', 'msg': 'x'},
          headers: {'retry-after': '42'},
        ),
      );
      try {
        await a.signUp(email: 'a@b.fr', data: const {});
        fail('devia lançar');
      } on PgAuthException catch (e) {
        expect(e.statusCode, '429');
        expect(e.code, 'over_email_send_rate_limit');
        expect(e.retryAfterSeconds, 42);
      }
    });
  });

  group('redeem', () {
    test('POST /auth/v1/redeem {token, kind} → sessão + metadados do fluxo',
        () async {
      final a = api(
        (_) => json(200, {
          'access_token': 'AT',
          'refresh_token': 'RT',
          'kind': 'confirmation',
          'needs_completion': false,
          'password_setup_required': true,
          'user': {'id': 'u1'},
        }),
      );
      final r = await a.redeem(token: 'tok', kind: 'confirmation');
      final body = jsonDecode(vistos.single.body);
      expect(body, {'token': 'tok', 'kind': 'confirmation'});
      expect(vistos.single.url.path, '/auth/v1/redeem');
      expect(r.accessToken, 'AT');
      expect(r.refreshToken, 'RT');
      expect(r.kind, 'confirmation');
      expect(r.passwordSetupRequired, isTrue);
      expect(r.needsCompletion, isFalse);
    });

    test('sem kind → só o token', () async {
      final a = api(
        (_) => json(200, {
          'access_token': 'AT',
          'refresh_token': 'RT',
          'kind': 'recovery',
        }),
      );
      await a.redeem(token: 'tok');
      expect(jsonDecode(vistos.single.body), {'token': 'tok'});
    });

    test('2º uso → otp_expired (400)', () async {
      final a = api(
        (_) => json(400, {'code': 'otp_expired', 'msg': 'Lien expiré'}),
      );
      expect(
        () => a.redeem(token: 'tok', kind: 'recovery'),
        throwsA(
          isA<PgAuthException>()
              .having((e) => e.code, 'code', 'otp_expired')
              .having((e) => e.statusCode, 'status', '400'),
        ),
      );
    });
  });

  group('passwordSet / passwordChange', () {
    test('password/set usa o token LIMITADO e devolve a sessão final',
        () async {
      final a = api(
        (_) => json(200, {'access_token': 'AT2', 'refresh_token': 'RT2'}),
      );
      final s = await a.passwordSet(password: 'Sup3rSecret!', accessToken: 'LIM');
      expect(vistos.single.url.path, '/auth/v1/password/set');
      expect(vistos.single.headers['Authorization'], 'Bearer LIM');
      expect(jsonDecode(vistos.single.body), {'password': 'Sup3rSecret!'});
      expect(s.accessToken, 'AT2');
      expect(s.refreshToken, 'RT2');
    });

    test('password/set: sessão limitada vencida → 403 session_not_found',
        () async {
      final a = api(
        (_) => json(403, {'code': 'session_not_found', 'msg': 'x'}),
      );
      expect(
        () => a.passwordSet(password: 'Sup3rSecret!', accessToken: 'LIM'),
        throwsA(isA<PgAuthException>().having((e) => e.statusCode, 's', '403')),
      );
    });

    test('password/change com senha atual; aceita o objeto user como resposta',
        () async {
      final a = api((_) => json(200, {'id': 'u1', 'email': 'a@b.fr'}));
      await a.passwordChange(
        newPassword: 'Nova#Senha99',
        currentPassword: 'Antiga#Senha1',
        accessToken: 'AT',
      );
      final rq = vistos.single;
      expect(rq.url.path, '/auth/v1/password/change');
      expect(rq.headers['Authorization'], 'Bearer AT');
      expect(jsonDecode(rq.body), {
        'new_password': 'Nova#Senha99',
        'current_password': 'Antiga#Senha1',
      });
    });

    test('password/change sem senha atual (sessão de link): sem a chave',
        () async {
      final a = api((_) => json(200, {'id': 'u1'}));
      await a.passwordChange(newPassword: 'Nova#Senha99', accessToken: 'AT');
      expect(jsonDecode(vistos.single.body), {'new_password': 'Nova#Senha99'});
    });
  });

  group('erros', () {
    test('5xx e rede → AuthRetryableFetchException (o cliente NÃO desloga)',
        () async {
      final a = api((_) => http.Response('boom', 503));
      expect(
        () => a.redeem(token: 't'),
        throwsA(isA<AuthRetryableFetchException>()),
      );
      final b = PgAuthApi(
        baseUrl: base,
        anonKey: anon,
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(
        () => b.redeem(token: 't'),
        throwsA(isA<AuthRetryableFetchException>()),
      );
    });

    test('corpo problem+json sem `code`: usa error_code', () async {
      final a = api(
        (_) => json(422, {'error_code': 'weak_password', 'msg': 'curta'}),
      );
      expect(
        () => a.passwordSet(password: 'x', accessToken: 'L'),
        throwsA(
          isA<PgAuthException>().having((e) => e.code, 'code', 'weak_password'),
        ),
      );
    });

    test('corpo ilegível 4xx → exceção com status, sem estourar o parser',
        () async {
      final a = api((_) => http.Response('<html>', 400));
      expect(
        () => a.redeem(token: 't'),
        throwsA(isA<PgAuthException>().having((e) => e.statusCode, 's', '400')),
      );
    });

    test('Retry-After inválido → null', () async {
      final a = api(
        (_) => json(429, {'code': 'over_request_rate_limit'},
            headers: {'retry-after': 'abc'}),
      );
      try {
        await a.redeem(token: 't');
        fail('devia lançar');
      } on PgAuthException catch (e) {
        expect(e.retryAfterSeconds, isNull);
      }
    });
  });
}
