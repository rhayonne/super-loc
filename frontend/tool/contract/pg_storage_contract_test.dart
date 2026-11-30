// Contrato REAL dos ARQUIVOS (E8b): o código do app (StorageService, PgStorageApi,
// DocumentsLocataireDatasource) contra gateway + api + Garage (S3) + PostgREST +
// sandbox + Mailpit. NÃO faz parte da suíte normal (`test/`). Rode por
// `scripts/api/e8b_contract.sh` (que sobe/confere a pilha e limpa o que criou).
//
//   PG_CONTRACT_URL / _ANON / _MAILPIT   como no e6
//   PG_CONTRACT_OWNER_EMAIL / _PASSWORD  proprietaire QA (bailleur do EDL de teste)
//   PG_CONTRACT_DB                        contêiner do Postgres (fixtures por psql)
//   PG_CONTRACT_ORIGIN                    origem do app (preflight CORS)
//
// Nunca imprime senha, token, link nem URL assinada: só passos e códigos.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member, deprecated_member_use
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/documents_locataire.dart';
import 'package:habitafrance/data/datasources/pg_auth_api.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/datasources/pg_storage_api.dart';
import 'package:habitafrance/data/datasources/storage_service.dart';
import 'package:habitafrance/data/models/auth_link.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _env(String k) {
  final v = Platform.environment[k];
  if (v == null || v.isEmpty) fail('Variável $k ausente — use scripts/api/e8b_contract.sh');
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

/// PNG 1×1 válido (assinatura/foto de teste).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
Uint8List _pdf(String tag) =>
    Uint8List.fromList('%PDF-1.4\n% $tag\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n'.codeUnits);

/// Um ator do teste (locataire/proprietaire): cliente de auth + jeton atual.
class _Actor {
  final SupabaseClient client;
  final String label;
  _Actor(this.client, this.label);
  String get uid => client.auth.currentUser!.id;
  Future<String?> token() async => client.auth.currentSession?.accessToken;
  PgStorageApi api(String url, String anon) =>
      PgStorageApi(baseUrl: url, anonKey: anon, tokenProvider: token);
}

void main() {
  // `Supabase.initialize` exige um binding ; ele troca `HttpOverrides` por um
  // cliente que responde 400 a tudo → restauramos a rede REAL (este teste não
  // roda na suíte normal, justamente porque fala com a pilha de verdade).
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late String url, anon, mailpit, dbContainer, origin;
  late PgAuthApi authApi;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  const senha = 'Sup3rSecret!e8b';
  final created = <_Actor>[];
  final cleanupRefs = <String>[]; // refs a apagar no fim (best-effort)
  int? immeubleId;
  int? edlId;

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

  Future<_Actor> newLocataire(String tag) async {
    final email = 'e8b-$tag-$stamp@example.fr';
    final c = mk();
    await authApi.signUp(
      email: email,
      data: PgAuthApi.signupData(fullName: 'Contrat $tag', typeCode: 'locataire'),
    );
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
    final a = _Actor(c, tag);
    created.add(a);
    return a;
  }

  /// `StorageService` fala com o backend COMO [who] (jeton dele).
  void as_(_Actor who) {
    // Como a deconnexão do app: as URLs assinadas em memória são de OUTRA conta.
    StorageService.clearSessionCaches();
    PgStorageApi.debugOverride = who.api(url, anon);
  }

  Future<String> psql(String sql) async {
    final r = await Process.run('docker', [
      'exec', '-i', dbContainer, 'psql', '-U', 'postgres', '-d', 'postgres',
      '-X', '-q', '-tA', '-v', 'ON_ERROR_STOP=1', '-c', sql,
    ]);
    if (r.exitCode != 0) fail('psql falhou (código ${r.exitCode})');
    return (r.stdout as String).trim();
  }

  Future<http.Response> raw(
    String method,
    String path, {
    _Actor? who,
    Object? body,
  }) async {
    final req = http.Request(method, Uri.parse('$url$path'))
      ..headers['apikey'] = anon;
    if (who != null) req.headers['Authorization'] = 'Bearer ${await who.token()}';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final c = http.Client();
    try {
      return await http.Response.fromStream(await c.send(req));
    } finally {
      c.close();
    }
  }

  setUpAll(() async {
    url = _env('PG_CONTRACT_URL');
    anon = _env('PG_CONTRACT_ANON');
    mailpit = _env('PG_CONTRACT_MAILPIT');
    dbContainer = _env('PG_CONTRACT_DB');
    origin = _env('PG_CONTRACT_ORIGIN');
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
    // Remove do Garage o que os testes criaram (o restore do banco NÃO toca o
    // volume do Garage) — cada dono apaga o que é seu.
    PgStorageApi.debugOverride = null;
    for (final ref in cleanupRefs) {
      for (final a in created) {
        try {
          as_(a);
          await StorageService.delete(ref);
        } catch (_) {/* não era dele */}
      }
    }
    PgStorageApi.debugOverride = null;
    if (edlId != null) await psql('delete from public.etat_de_lieux where id=$edlId');
    if (immeubleId != null) {
      await psql('delete from public."Immeubles" where id=$immeubleId');
    }
  });

  test('PÚBLICO: foto → URL pública anônima (Cache-Control de 1 ano) → remoção; '
      'gif e HTML disfarçado são recusados', () async {
    final l1 = await newLocataire('foto');
    as_(l1);

    final photoUrl = await StorageService.upload(
      bytes: _png,
      filename: 'IMG_1.PNG',
      folder: 'chambres',
    );
    cleanupRefs.add(photoUrl);
    expect(photoUrl, startsWith('$url/storage/v1/object/public/photos/chambres/${l1.uid}/'));
    print('OK  upload(chambres) → URL pública do gateway, pasta do dono (uid do JWT)');

    final anon_ = await http.get(Uri.parse(photoUrl)); // SEM token
    expect(anon_.statusCode, 200);
    expect(anon_.bodyBytes, _png);
    expect(anon_.headers['cache-control'], contains('max-age=31536000'));
    expect(anon_.headers['cache-control'], contains('immutable'));
    print('OK  GET público sem token → 200, bytes idênticos, Cache-Control 1 ano imutável');

    expect(StorageService.thumbnailUrl(photoUrl, 400), photoUrl);
    expect(await StorageService.downloadBytes(photoUrl), _png);
    print('OK  sem miniatura (original), downloadBytes(URL pública) → bytes');

    // gif: recusado SEM tocar a rede; HTML com nome .png: idem (assinatura binária).
    for (final bytes in [
      Uint8List.fromList('GIF89a'.codeUnits + List.filled(10, 1)),
      Uint8List.fromList('<html><script>alert(1)</script></html>'.codeUnits),
    ]) {
      await expectLater(
        StorageService.upload(bytes: bytes, filename: 'x.png', folder: 'chambres'),
        throwsA(isA<PgStorageException>()),
      );
    }
    print('OK  gif e HTML disfarçado recusados no cliente (frase em francês)');

    // Outro locataire não apaga a foto do primeiro; o dono apaga.
    final l2 = await newLocataire('foto2');
    as_(l2);
    await expectLater(StorageService.delete(photoUrl), throwsA(isA<PgStorageException>()));
    expect((await http.get(Uri.parse(photoUrl))).statusCode, 200);
    print('OK  outro locataire NÃO apaga a foto (403), ela continua pública');
    as_(l1);
    await StorageService.delete(photoUrl);
    expect((await http.get(Uri.parse(photoUrl))).statusCode, 404);
    print('OK  o dono apaga → GET público 404');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('ASSINATURA: sem cache, só o dono, nunca URL assinada, remoção', () async {
    final l1 = await newLocataire('sig');
    final l2 = await newLocataire('sig2');
    as_(l1);
    final ref = await StorageService.upload(
      bytes: _png,
      filename: 'signature.png',
      folder: 'signatures',
    );
    cleanupRefs.add(ref);
    expect(ref, startsWith('doc:signatures/${l1.uid}/'));
    expect(StorageService.isSignatureRef(ref), isTrue);
    print('OK  upload(signatures) → doc:signatures/<uid>/…');

    expect(await StorageService.downloadBytes(ref), _png);
    final r = await raw('GET', '/storage/v1/object/documents/${StorageService.pathOfRef(ref)}',
        who: l1);
    expect(r.statusCode, 200);
    expect(r.headers['cache-control'], contains('no-store'));
    print('OK  GET com sessão → 200, Cache-Control: no-store');

    await expectLater(StorageService.resolveUrl(ref), throwsA(isA<PgStorageException>()));
    final sign = await raw('POST',
        '/storage/v1/object/sign/documents/${StorageService.pathOfRef(ref)}',
        who: l1, body: {'expires_in': 60});
    expect(sign.statusCode, 400);
    print('OK  resolveUrl(assinatura) lança localmente; servidor recusa o sign (400)');

    as_(l2);
    expect(await StorageService.downloadBytes(ref), isNull);
    expect((await raw('GET', '/storage/v1/object/documents/${StorageService.pathOfRef(ref)}',
            who: l2)).statusCode, 403);
    expect((await raw('GET', '/storage/v1/object/documents/${StorageService.pathOfRef(ref)}')).statusCode, 401);
    print('OK  outro locataire → null/403 ; sem token → 401');

    as_(l1);
    await StorageService.delete(ref);
    expect(await StorageService.downloadBytes(ref), isNull);
    print('OK  remoção pelo dono → 404/null');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('COFRE: upload pelo datasource REAL → linha com o caminho do SERVIDOR → '
      'dono lê → outro locataire e bailleur sem vínculo 403 → bailleur ligado lê → '
      'substituição atômica → remoção', () async {
    final l1 = await newLocataire('cofre');
    final l2 = await newLocataire('cofre2');
    final owner = _Actor(mk(), 'camille');
    await owner.client.auth.signInWithPassword(
      email: _env('PG_CONTRACT_OWNER_EMAIL'),
      password: _env('PG_CONTRACT_OWNER_PASSWORD'),
    );
    created.add(owner);

    // Sessão global do app (Supabase.instance) = l1, como no navegador.
    await Supabase.instance.client.auth.setSession(
      l1.client.auth.currentSession!.refreshToken!,
      accessToken: l1.client.auth.currentSession!.accessToken,
    );
    as_(l1);
    final types = await DocumentsLocataireDatasource.listTypes();
    final rib = types.firstWhere((t) => t.code == 'rib');

    final doc1 = await DocumentsLocataireDatasource.upload(
      type: rib,
      bytes: _pdf('um'),
      filename: 'scaled_rib.pdf',
    );
    // O caminho gravado é o do servidor (coffre/<uid>/<hex>.pdf), NÃO o que o
    // cliente teria inventado (DocumentRules.pathFor = <microssegundos>.pdf).
    expect(doc1.storagePath, matches(RegExp('^coffre/${l1.uid}/[0-9a-f]{32}\\.pdf\$')));
    cleanupRefs.add(doc1.ref);
    print('OK  DocumentsLocataireDatasource.upload(PDF) → storage_path do servidor '
        '(satisfaz documents_locataire_path_chk)');

    expect(await StorageService.downloadBytes(doc1.ref), _pdf('um'));
    print('OK  dono lê o próprio documento');

    as_(l2);
    expect(await StorageService.downloadBytes(doc1.ref), isNull);
    expect((await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: l2)).statusCode, 403);
    final livre = await raw('GET', '/storage/v1/object/documents/coffre/${l1.uid}/00000000000000000000000000000000.pdf', who: l2);
    expect(livre.statusCode, 403);
    expect(livre.body, (await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: l2)).body,
        reason: 'mesmo corpo para « existe » e « não existe » (sem oráculo)');
    print('OK  outro locataire → 403, corpo idêntico ao de um arquivo inexistente');

    expect((await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: owner)).statusCode, 403);
    print('OK  bailleur SEM vínculo → 403');

    // Vínculo real: EDL de entrada do locataire + assinatura DO LOCATAIRE
    // (anti-colheita: sem ela o bailleur continua barrado).
    final ownerId = owner.uid;
    immeubleId = int.parse(await psql(
        "insert into public.\"Immeubles\" (owner_id, type_id, name, address) values ('$ownerId', 1, 'E8b contrato', '1 rue X') returning id"));
    edlId = int.parse(await psql(
        "insert into public.etat_de_lieux (proprietaire_id, locataire_id, immeuble_id, type_bail, type_edl, date_etat_lieux, situation, partie) "
        "values ('$ownerId', '${l1.uid}', $immeubleId, 'individuel', 'entree', date '2026-12-01', 'en_cours', 'privative') returning id"));
    expect((await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: owner)).statusCode, 403);
    print('OK  bailleur com EDL mas SEM assinatura do locataire → 403 (anti-colheita)');
    await psql("insert into public.signature_audit (etat_de_lieux_id, document_type, role, signer_id, document_hash) "
        "values ($edlId, 'edl', 'locataire', '${l1.uid}', 'e8b')");
    final lido = await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: owner);
    expect(lido.statusCode, 200);
    expect(lido.bodyBytes, _pdf('um'));
    expect(lido.headers['cache-control'], contains('no-store'));
    print('OK  bailleur LIGADO (locataire assinou) → 200, no-store');
    final w = await raw('DELETE', '/storage/v1/object/documents', who: owner,
        body: {'prefixes': [doc1.storagePath]});
    expect(w.statusCode, 403);
    final s = await raw('POST', '/storage/v1/object/sign/documents/${doc1.storagePath}',
        who: owner, body: {'expires_in': 60});
    expect(s.statusCode, 400, reason: 'terceiros nunca recebem URL assinada do cofre');
    print('OK  bailleur NÃO apaga (403) nem recebe URL assinada (400)');

    // Substituição atômica (rib = tipo « um só arquivo »): o trigger inativa o
    // antigo, o cliente purga linha + arquivo.
    as_(l1);
    final doc2 = await DocumentsLocataireDatasource.upload(
      type: rib,
      bytes: _pdf('dois'),
      filename: 'rib2.pdf',
    );
    cleanupRefs.add(doc2.ref);
    expect(doc2.storagePath, isNot(doc1.storagePath));
    expect(await StorageService.downloadBytes(doc1.ref), isNull,
        reason: 'o arquivo antigo foi purgado');
    expect((await raw('GET', '/storage/v1/object/documents/${doc1.storagePath}', who: owner)).statusCode, 403);
    expect((await raw('GET', '/storage/v1/object/documents/${doc2.storagePath}', who: owner)).statusCode, 200);
    final ativos = await DocumentsLocataireDatasource.listForLocataire(l1.uid);
    expect(ativos.where((d) => d.typeCode == 'rib').map((d) => d.id), [doc2.id]);
    print('OK  substituição: antigo purgado e 403 para o bailleur; novo legível');

    // Remoção pelo dono (linha + arquivo).
    await DocumentsLocataireDatasource.delete(doc2);
    expect(await StorageService.downloadBytes(doc2.ref), isNull);
    print('OK  remoção pelo dono (linha + arquivo)');

    // (O fim de contrato — sortie finalisée → acesso cortado — NÃO é exercido
    // aqui: finalizar uma sortie cria um arquivo IMUTÁVEL (F11) que sujaria o
    // sandbox. Está coberto por StorageHttpIT no backend.)
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('EDL: foto com URL assinada curta só para as duas partes; CORS do navegador '
      'nas rotas e no PUT', () async {
    final l1 = await newLocataire('edl');
    final other = await newLocataire('edl2');
    final owner = created.firstWhere((a) => a.label == 'camille',
        orElse: () => throw StateError('o teste do cofre cria o bailleur'));
    expect(edlId, isNotNull);

    // Para ESTE teste o EDL tem que ter l1 como locataire.
    final edl2 = int.parse(await psql(
        "insert into public.etat_de_lieux (proprietaire_id, locataire_id, immeuble_id, type_bail, type_edl, date_etat_lieux, situation, partie) "
        "values ('${owner.uid}', '${l1.uid}', $immeubleId, 'individuel', 'entree', date '2026-12-03', 'en_cours', 'privative') returning id"));
    as_(l1);
    final ref = await StorageService.upload(
      bytes: _png,
      filename: 'mur.png',
      folder: 'etat_de_lieux/$edl2/murs',
    );
    cleanupRefs.add(ref);
    expect(ref, startsWith('doc:etat_de_lieux/$edl2/murs/${l1.uid}/'));
    print('OK  upload(etat_de_lieux/<id>/murs) → doc:… (autor = pasta)');

    final signed = await StorageService.resolveUrl(ref);
    final direto = await http.get(Uri.parse(signed)); // direto no S3, SEM token
    expect(direto.statusCode, 200);
    expect(direto.bodyBytes, _png);
    expect(await StorageService.resolveUrl(ref), signed, reason: 'cache em memória');
    print('OK  resolveUrl → URL assinada curta, GET direto no S3 → 200 (e em cache)');

    as_(owner);
    expect(await StorageService.downloadBytes(ref), _png, reason: 'a outra parte lê');
    as_(other);
    await expectLater(StorageService.resolveUrl(ref), throwsA(isA<PgStorageException>()));
    expect(await StorageService.downloadBytes(ref), isNull);
    print('OK  a outra parte lê ; um terceiro → 403 (sem URL, sem bytes)');

    as_(owner);
    await expectLater(StorageService.delete(ref), throwsA(isA<PgStorageException>()));
    as_(l1);
    await StorageService.delete(ref);
    expect(await StorageService.downloadBytes(ref), isNull);
    print('OK  só o autor apaga (a outra parte → 403)');
    await psql('delete from public.etat_de_lieux where id=$edl2');

    // ── CORS (o navegador faz preflight; o curl do E8a não era o Flutter web) ──
    Future<void> pre(String what, String url, String method, String headers) async {
      final req = http.Request('OPTIONS', Uri.parse(url))
        ..headers.addAll({
          'Origin': origin,
          'Access-Control-Request-Method': method,
          'Access-Control-Request-Headers': headers,
        });
      final c = http.Client();
      final r = await http.Response.fromStream(await c.send(req));
      c.close();
      expect(r.statusCode, anyOf(200, 204), reason: '$what: ${r.statusCode}');
      final acao = r.headers['access-control-allow-origin'];
      expect(acao, anyOf(origin, '*'), reason: '$what: ACAO=$acao');
      final allowH = (r.headers['access-control-allow-headers'] ?? '').toLowerCase();
      for (final h in headers.split(',')) {
        expect(allowH == '*' || allowH.contains(h.trim()), isTrue, reason: '$what: cabeçalho $h não permitido ($allowH)');
      }
      final allowM = (r.headers['access-control-allow-methods'] ?? '').toUpperCase();
      expect(allowM == '*' || allowM.contains(method), isTrue, reason: '$what: método $method ($allowM)');
      print('OK  preflight CORS $what → ${r.statusCode}');
    }

    await pre('POST upload-url', '$url/storage/v1/object/upload-url', 'POST',
        'authorization,content-type,apikey');
    await pre('POST commit', '$url/storage/v1/object/commit', 'POST',
        'authorization,content-type,apikey');
    await pre('POST sign', '$url/storage/v1/object/sign/documents/etat_de_lieux/1/a/b/c.png', 'POST',
        'authorization,content-type,apikey');
    await pre('GET documents', '$url/storage/v1/object/documents/signatures/u/a.png', 'GET',
        'authorization,apikey');
    await pre('DELETE photos', '$url/storage/v1/object/photos', 'DELETE',
        'authorization,content-type,apikey');
    // PUT direto ao S3 (endpoint público): origem do app + cabeçalhos assinados.
    as_(l1);
    final slot = await raw('POST', '/storage/v1/object/upload-url', who: l1, body: {
      'folder': 'chambres',
      'content_type': 'image/png',
      'size': _png.length,
    });
    final putUrl = jsonDecode(slot.body)['url'] as String;
    await pre('PUT S3 público', putUrl, 'PUT', 'content-type,cache-control');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
