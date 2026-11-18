import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/password_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Bug S2-21 : la vérification de l'ancien mot de passe passait par un
// SupabaseClient éphémère dont signIn/signOut se propageaient au client
// principal (BroadcastChannel web) → déconnexion + mot de passe jamais changé.
// Désormais : POST HTTP direct. Ces tests tournent SANS `Supabase.initialize` :
// si le code touchait `Supabase.instance` (client principal ou éphémère), il
// lèverait — preuve qu'aucun client gotrue n'est utilisé pour la vérification.
const _base = 'http://127.0.0.1:54321/';
const _anon = 'anon-key-de-test';

PasswordResult? _applied;
String? _appliedWith;

Future<PasswordResult> _apply(String next) async {
  _appliedWith = next;
  return _applied = const PasswordResult.success(PasswordService.changedMessage);
}

Future<PasswordResult> _change(http.Client c, {String current = 'ancien-mdp'}) {
  return PasswordService.changePasswordFor(
    email: 'jean@exemple.fr',
    current: current,
    next: 'nouveau-mdp-8',
    baseUrl: _base,
    anonKey: _anon,
    client: c,
    apply: _apply,
  );
}

void main() {
  setUp(() {
    _applied = null;
    _appliedWith = null;
  });

  group('PasswordService.changePasswordFor — vérification par POST direct', () {
    test('mot de passe correct : 200 → applique le nouveau, requête conforme',
        () async {
      late http.Request seen;
      final c = MockClient((req) async {
        seen = req;
        return http.Response('{"access_token":"x","refresh_token":"y"}', 200);
      });
      final r = await _change(c);
      expect(r.ok, isTrue);
      expect(r.message, PasswordService.changedMessage);
      expect(_appliedWith, 'nouveau-mdp-8');
      // Requête : bon endpoint, bons en-têtes, bon corps.
      expect(seen.method, 'POST');
      expect(seen.url.path, '/auth/v1/token');
      expect(seen.url.queryParameters['grant_type'], 'password');
      expect(seen.headers['apikey'], _anon);
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(seen.body), {
        'email': 'jean@exemple.fr',
        'password': 'ancien-mdp',
      });
    });

    test('mot de passe incorrect : 400 invalid_grant → message clair, rien appliqué',
        () async {
      final c = MockClient(
        (_) async => http.Response(
          '{"error":"invalid_grant","error_description":"Invalid login credentials"}',
          400,
        ),
      );
      final r = await _change(c, current: 'faux');
      expect(r.ok, isFalse);
      expect(r.message, 'Ancien mot de passe incorrect.');
      expect(r.sessionExpired, isFalse);
      expect(_applied, isNull, reason: 'le nouveau mot de passe ne doit pas être posé');
      // Le mot de passe saisi n'apparaît dans aucun message.
      expect(r.message, isNot(contains('faux')));
    });

    test('erreur réseau : message de connexion, rien appliqué, pas de throw',
        () async {
      final c = MockClient((_) async => throw const SocketException('hors-ligne'));
      final r = await _change(c);
      expect(r.ok, isFalse);
      expect(r.message, contains('Connexion impossible'));
      expect(_applied, isNull);
    });

    test('429 : limite de débit', () async {
      final c = MockClient((_) async => http.Response('{}', 429));
      final r = await _change(c);
      expect(r.ok, isFalse);
      expect(r.message, contains('Trop de demandes'));
      expect(_applied, isNull);
    });

    test('500 : erreur générique en français', () async {
      final c = MockClient((_) async => http.Response('boom', 500));
      final r = await _change(c);
      expect(r.ok, isFalse);
      expect(r.message, contains('Impossible de vérifier'));
      expect(_applied, isNull);
    });

    test("un échec de l'application du nouveau mot de passe est remonté tel quel",
        () async {
      final c = MockClient((_) async => http.Response('{}', 200));
      final r = await PasswordService.changePasswordFor(
        email: 'jean@exemple.fr',
        current: 'ancien-mdp',
        next: 'nouveau-mdp-8',
        baseUrl: _base,
        anonKey: _anon,
        client: c,
        apply: (_) async => const PasswordResult.failure(
          "Le nouveau mot de passe doit être différent de l'ancien.",
        ),
      );
      expect(r.ok, isFalse);
      expect(r.message, contains('différent'));
    });

    test('une exception de apply ne fuit pas (aucune erreur non gérée)', () async {
      final c = MockClient((_) async => http.Response('{}', 200));
      final r = await PasswordService.changePasswordFor(
        email: 'jean@exemple.fr',
        current: 'ancien-mdp',
        next: 'nouveau-mdp-8',
        baseUrl: _base,
        anonKey: _anon,
        client: c,
        apply: (_) async => throw StateError('inattendu'),
      );
      expect(r.ok, isFalse);
      expect(r.message, isNotEmpty);
    });
  });

  group('PasswordService.resolveRedirectBase — origine courante (W4-17)', () {
    const conf = 'http://localhost:44785/';
    String r(String? origin, {String configured = conf}) =>
        PasswordService.resolveRedirectBase(
          configured: configured,
          currentOrigin: origin,
        );

    test('127.0.0.1 même port → on garde l\'origine courante', () {
      expect(r('http://127.0.0.1:44785'), 'http://127.0.0.1:44785/');
    });
    test('même origine → configuration inchangée', () {
      expect(r('http://localhost:44785'), conf);
    });
    test('configuré en 127.0.0.1, page en localhost → localhost', () {
      expect(
        r('http://localhost:44785', configured: 'http://127.0.0.1:44785/'),
        'http://localhost:44785/',
      );
    });
    test('autre port, autre schéma ou autre domaine → configuration', () {
      expect(r('http://127.0.0.1:9999'), conf);
      expect(r('https://127.0.0.1:44785'), conf);
      expect(r('https://evil.example'), conf);
    });
    test('prod : jamais remplacée par une origine quelconque', () {
      const prod = 'https://rhayonne.github.io/super-loc/';
      expect(r('https://evil.example', configured: prod), prod);
      expect(r('http://localhost:44785', configured: prod), prod);
    });
    test('origine absente / illisible → configuration', () {
      expect(r(null), conf);
      expect(r(''), conf);
      expect(r('pas une url'), conf);
    });
    test('le lien de récupération garde recovery=1 sur la base choisie', () {
      expect(
        Uri.parse(PasswordService.recoveryRedirectUrl).queryParameters,
        containsPair('recovery', '1'),
      );
    });
  });

  group('Client principal jamais touché', () {
    test('la vérification n\'émet qu\'UNE requête HTTP et aucun signOut/signIn',
        () async {
      var calls = 0;
      final paths = <String>[];
      final c = MockClient((req) async {
        calls++;
        paths.add(req.url.path);
        return http.Response('{}', 200);
      });
      final r = await _change(c);
      expect(r.ok, isTrue);
      expect(calls, 1);
      // Aucun appel à /logout (le signOut du client éphémère était la cause).
      expect(paths, ['/auth/v1/token']);
      expect(paths.any((p) => p.contains('logout')), isFalse);
    });

    test('l\'URL de base avec « / » final est normalisée', () async {
      late Uri url;
      final c = MockClient((req) async {
        url = req.url;
        return http.Response('{}', 200);
      });
      await PasswordService.verifyCurrentPassword(
        email: 'a@b.fr',
        password: 'x',
        baseUrl: 'http://127.0.0.1:54321///',
        anonKey: _anon,
        client: c,
      );
      expect(url.toString(), startsWith('http://127.0.0.1:54321/auth/v1/token?'));
    });

    test('vérification : 200→ok · 400→wrong · réseau→network', () async {
      Future<PasswordVerification> v(MockClient c) =>
          PasswordService.verifyCurrentPassword(
            email: 'a@b.fr',
            password: 'x',
            baseUrl: _base,
            anonKey: _anon,
            client: c,
          );
      expect(await v(MockClient((_) async => http.Response('{}', 200))),
          PasswordVerification.ok);
      expect(await v(MockClient((_) async => http.Response('{}', 400))),
          PasswordVerification.wrong);
      expect(await v(MockClient((_) async => throw http.ClientException('x'))),
          PasswordVerification.network);
    });
  });
}
