import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// `PasswordService` sur la cible `pg` : ni `updateUser` ni vérification via
/// `/token` — un seul `POST /auth/v1/password/change`.
void main() {
  late List<http.Request> vistos;

  PgAuthFlow flow() {
    vistos = [];
    return PgAuthFlow(
      api: PgAuthApi(
        baseUrl: 'http://gw.test',
        anonKey: 'a',
        client: MockClient((rq) async {
          vistos.add(rq);
          return http.Response('{}', 200,
              headers: {'content-type': 'application/json'});
        }),
      ),
      adoptSession: (_, _) async {},
      currentAccessToken: () => 'TOK',
      afterFirstPassword: () async {},
      refreshUser: () async {},
    );
  }

  setUp(() {
    dotenv.loadFromString(envString: 'DB_TARGET=pg');
    final f = flow();
    PasswordService.pgFlowOverride = () => f;
  });
  tearDown(() => PasswordService.pgFlowOverride = null);

  test('updatePassword (lien de récupération/invitation) : sans ancien mot de '
      'passe, ni Supabase.instance', () async {
    final r = await PasswordService.updatePassword('Nova#Senha99');
    expect(r.ok, isTrue);
    expect(vistos.single.url.path, '/auth/v1/password/change');
    expect(jsonDecode(vistos.single.body), {'new_password': 'Nova#Senha99'});
  });

  test('changePassword (Mon Profil) : ancien + nouveau en UNE requête',
      () async {
    final r = await PasswordService.changePassword(
      current: 'Antiga#1234',
      next: 'Nova#Senha99',
    );
    expect(r.ok, isTrue);
    expect(vistos, hasLength(1)); // pas de /token?grant_type=password avant
    expect(vistos.single.url.path, '/auth/v1/password/change');
    expect(jsonDecode(vistos.single.body), {
      'new_password': 'Nova#Senha99',
      'current_password': 'Antiga#1234',
    });
  });
}
