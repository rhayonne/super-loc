import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Orquestração do fluxo de auth do novo backend (E6), sem rede nem Supabase.
void main() {
  late List<http.Request> vistos;
  late List<String> adotadas; // "refresh|access" das sessões adotadas pelo cliente
  late int notificacoes;
  late int refrescos;
  String? tokenAtual;

  http.Response json(int s, Object b, {Map<String, String>? h}) =>
      http.Response(jsonEncode(b), s,
          headers: {'content-type': 'application/json', ...?h});

  PgAuthFlow flow(http.Response Function(http.Request) resp) {
    vistos = [];
    adotadas = [];
    notificacoes = 0;
    refrescos = 0;
    tokenAtual = 'ATUAL';
    return PgAuthFlow(
      api: PgAuthApi(
        baseUrl: 'http://gw.test',
        anonKey: 'anon',
        client: MockClient((rq) async {
          vistos.add(rq);
          return resp(rq);
        }),
      ),
      adoptSession: (refresh, access) async => adotadas.add('$refresh|$access'),
      currentAccessToken: () => tokenAtual,
      afterFirstPassword: () async => notificacoes++,
      refreshUser: () async => refrescos++,
    );
  }

  const link = AuthLink(token: 'tok', rawKind: 'confirmation');

  group('redeem', () {
    test('confirmation: guarda a sessão LIMITADA em memória e NÃO a adota',
        () async {
      final f = flow((_) => json(200, {
            'access_token': 'LIM',
            'refresh_token': 'RLIM',
            'kind': 'confirmation',
            'password_setup_required': true,
          }));
      final o = await f.redeem(link);
      expect(o.status, RedeemStatus.setupRequired);
      expect(o.kind, AuthLinkKind.confirmation);
      expect(f.hasPendingSetup, isTrue);
      // setSession com a limitada faria signedIn → Realtime/Permissions/AuthGate
      // chamando o PostgREST e recebendo 401.
      expect(adotadas, isEmpty);
    });

    test('recovery: sessão normal adotada pelo cliente', () async {
      final f = flow((_) => json(200, {
            'access_token': 'AT',
            'refresh_token': 'RT',
            'kind': 'recovery',
            'needs_completion': false,
            'password_setup_required': false,
          }));
      final o = await f.redeem(const AuthLink(token: 't', rawKind: 'recovery'));
      expect(o.status, RedeemStatus.signedIn);
      expect(o.kind, AuthLinkKind.recovery);
      expect(adotadas, ['RT|AT']);
      expect(f.hasPendingSetup, isFalse);
    });

    test('invitation: needsCompletion propagado', () async {
      final f = flow((_) => json(200, {
            'access_token': 'AT',
            'refresh_token': 'RT',
            'kind': 'invite',
            'needs_completion': true,
          }));
      final o = await f.redeem(const AuthLink(token: 't', rawKind: 'invite'));
      expect(o.needsCompletion, isTrue);
      expect(o.kind, AuthLinkKind.invite);
    });

    test('o tipo anunciado pelo SERVIDOR prevalece sobre o da URL', () async {
      final f = flow((_) => json(200, {
            'access_token': 'AT',
            'refresh_token': 'RT',
            'kind': 'recovery',
          }));
      final o = await f.redeem(const AuthLink(token: 't', rawKind: 'login_unlock'));
      expect(o.kind, AuthLinkKind.recovery);
    });

    test('otp_expired → expired (nunca « erro genérico »)', () async {
      final f = flow((_) => json(400, {'code': 'otp_expired', 'msg': 'x'}));
      final o = await f.redeem(link);
      expect(o.status, RedeemStatus.expired);
      expect(f.hasPendingSetup, isFalse);
      expect(adotadas, isEmpty);
    });

    test('rede/5xx → failed com mensagem em francês (o link pode ser reaberto)',
        () async {
      final f = flow((_) => http.Response('x', 503));
      final o = await f.redeem(link);
      expect(o.status, RedeemStatus.failed);
      expect(o.message, contains('Connexion impossible'));
    });

    test('429 → failed com o Retry-After', () async {
      final f = flow((_) => json(429, {'code': 'over_request_rate_limit'},
          h: {'retry-after': '20'}));
      final o = await f.redeem(link);
      expect(o.status, RedeemStatus.failed);
      expect(o.message, 'Trop de tentatives, réessayez dans 20 s.');
    });

    test('falha ao adotar a sessão → failed (e nada fica pendente)', () async {
      final f = PgAuthFlow(
        api: PgAuthApi(
          baseUrl: 'http://gw.test',
          anonKey: 'a',
          client: MockClient((_) async => json(200, {
                'access_token': 'AT',
                'refresh_token': 'RT',
                'kind': 'recovery',
              })),
        ),
        adoptSession: (_, _) async => throw StateError('boom'),
        currentAccessToken: () => null,
        afterFirstPassword: () async {},
        refreshUser: () async {},
      );
      final o = await f.redeem(const AuthLink(token: 't', rawKind: 'recovery'));
      expect(o.status, RedeemStatus.failed);
    });
  });

  group('completeFirstPassword', () {
    Future<PgAuthFlow> comLimitada(
      http.Response Function(http.Request) setResp,
    ) async {
      final f = flow((rq) {
        if (rq.url.path.endsWith('/redeem')) {
          return json(200, {
            'access_token': 'LIM',
            'refresh_token': 'RLIM',
            'kind': 'confirmation',
            'password_setup_required': true,
          });
        }
        return setResp(rq);
      });
      await f.redeem(link);
      vistos.clear();
      return f;
    }

    test('usa o token limitado, adota SÓ a sessão final e então notifica',
        () async {
      final f = await comLimitada(
        (_) => json(200, {'access_token': 'AT2', 'refresh_token': 'RT2'}),
      );
      final r = await f.completeFirstPassword('Sup3rSecret!');
      expect(r.ok, isTrue);
      expect(vistos.single.url.path, '/auth/v1/password/set');
      expect(vistos.single.headers['Authorization'], 'Bearer LIM');
      expect(adotadas, ['RT2|AT2']); // nunca RLIM|LIM
      expect(f.hasPendingSetup, isFalse);
      expect(notificacoes, 1);
    });

    test('sem sessão pendente → sessionExpired (sem chamar a rede)', () async {
      final f = flow((_) => json(200, {}));
      final r = await f.completeFirstPassword('Sup3rSecret!');
      expect(r.ok, isFalse);
      expect(r.sessionExpired, isTrue);
      expect(vistos, isEmpty);
    });

    test('senha fraca (422): erro de campo, a sessão limitada continua válida',
        () async {
      final f = await comLimitada(
        (_) => json(422, {'code': 'weak_password', 'msg': 'curta'}),
      );
      final r = await f.completeFirstPassword('Sup3rSecret!');
      expect(r.ok, isFalse);
      expect(r.sessionExpired, isFalse);
      expect(r.message, contains('faible'));
      expect(f.hasPendingSetup, isTrue); // dá para tentar de novo
      expect(notificacoes, 0);
    });

    test('403 (limitada vencida/replay) → sessionExpired e limpa o pendente',
        () async {
      final f = await comLimitada(
        (_) => json(403, {'code': 'session_not_found', 'msg': 'x'}),
      );
      final r = await f.completeFirstPassword('Sup3rSecret!');
      expect(r.sessionExpired, isTrue);
      expect(f.hasPendingSetup, isFalse);
      expect(adotadas, isEmpty);
    });

    test('rede fora: mensagem de rede, pendente preservado', () async {
      final f = await comLimitada((_) => http.Response('x', 502));
      final r = await f.completeFirstPassword('Sup3rSecret!');
      expect(r.ok, isFalse);
      expect(r.sessionExpired, isFalse);
      expect(r.message, contains('Connexion impossible'));
      expect(f.hasPendingSetup, isTrue);
    });

    test('a notificação ao admin falhar NÃO derruba o sucesso', () async {
      final f = PgAuthFlow(
        api: PgAuthApi(
          baseUrl: 'http://gw.test',
          anonKey: 'a',
          client: MockClient((rq) async => rq.url.path.endsWith('/redeem')
              ? json(200, {
                  'access_token': 'L',
                  'refresh_token': 'RL',
                  'kind': 'confirmation',
                  'password_setup_required': true,
                })
              : json(200, {'access_token': 'A', 'refresh_token': 'R'})),
        ),
        adoptSession: (_, _) async {},
        currentAccessToken: () => null,
        afterFirstPassword: () async => throw StateError('smtp'),
        refreshUser: () async {},
      );
      await f.redeem(link);
      expect((await f.completeFirstPassword('Sup3rSecret!')).ok, isTrue);
    });
  });

  group('changePassword (Mon Profil / lien de récupération / convite)', () {
    test('com senha atual: uma só chamada, depois atualiza o usuário', () async {
      final f = flow((_) => json(200, {'id': 'u'}));
      final r = await f.changePassword(
        newPassword: 'Nova#Senha99',
        currentPassword: 'Antiga#1234',
      );
      expect(r.ok, isTrue);
      expect(r.message, PasswordService.changedMessage);
      expect(vistos.single.headers['Authorization'], 'Bearer ATUAL');
      expect(jsonDecode(vistos.single.body), {
        'new_password': 'Nova#Senha99',
        'current_password': 'Antiga#1234',
      });
      expect(refrescos, 1); // needs_completion/metadados frescos
    });

    test('senha atual errada → mensagem dedicada', () async {
      final f = flow((_) => json(400, {'code': 'invalid_credentials', 'msg': 'x'}));
      final r = await f.changePassword(
        newPassword: 'Nova#Senha99',
        currentPassword: 'errada',
      );
      expect(r.message, 'Ancien mot de passe incorrect.');
      expect(r.sessionExpired, isFalse);
    });

    test('same_password e weak_password', () async {
      var f = flow((_) => json(422, {'code': 'same_password', 'msg': 'x'}));
      expect((await f.changePassword(newPassword: 'a', currentPassword: 'b')).message,
          contains('différent'));
      f = flow((_) => json(422, {'code': 'weak_password', 'msg': 'x'}));
      expect((await f.changePassword(newPassword: 'a', currentPassword: 'b')).message,
          contains('faible'));
    });

    test('lien (sem senha atual) com mais de 15 min: 403 → sessionExpired',
        () async {
      final f = flow((_) =>
          json(403, {'code': 'reauthentication_needed', 'msg': 'x'}));
      final r = await f.changePassword(newPassword: 'Nova#Senha99');
      expect(r.sessionExpired, isTrue);
    });

    test('sem sessão → sessionExpired, sem rede', () async {
      final f = flow((_) => json(200, {}));
      tokenAtual = null;
      final r = await f.changePassword(newPassword: 'Nova#Senha99');
      expect(r.sessionExpired, isTrue);
      expect(vistos, isEmpty);
    });

    test('429 com Retry-After → « dans N s »', () async {
      final f = flow((_) => json(429, {'code': 'over_request_rate_limit'},
          h: {'retry-after': '30'}));
      final r = await f.changePassword(newPassword: 'a', currentPassword: 'b');
      expect(r.message, 'Trop de tentatives, réessayez dans 30 s.');
    });
  });
}
