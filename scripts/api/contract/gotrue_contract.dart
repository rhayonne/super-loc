import 'dart:convert';
import 'dart:io';
import 'package:gotrue/gotrue.dart';

// Contrato: o gotrue-dart REAL (2.27.3) contra o backend Java. Imprime só status/códigos, nunca tokens.
// Uso: dart run gotrue_contract.dart http://127.0.0.1:54430/auth/v1 [implicit|pkce] [http://127.0.0.1:54425/api/v1]
// (padrão PKCE = o modo do supabase_flutter 2.x; o 3º argumento é a API do Mailpit, de onde sai o link de confirmação)
Future<void> main(List<String> args) async {
  final base = args[0]; // http://127.0.0.1:54430/auth/v1
  final email = 'dart-${DateTime.now().microsecondsSinceEpoch}@example.fr';
  const senha = 'Sup3rSecret!xyz';
  final c = GoTrueClient(url: base, headers: {'apikey': 'anon-key-de-teste'}, asyncStorage: _Mem(), flowType: args.length > 1 && args[1] == 'implicit' ? AuthFlowType.implicit : AuthFlowType.pkce);
  var ok = 0, falhas = 0;
  void check(String nome, bool cond) { if (cond) { ok++; print('OK   $nome'); } else { falhas++; print('FALHA $nome'); } }

  final mailpit = args.length > 2 ? args[2] : 'http://127.0.0.1:54425/api/v1';

  // E4c (decisão 30/11): /signup só com o e-mail (a senha do gotrue-dart é obrigatória no Dart: o app NOVO usa HTTP
  // direto; o backend DESCARTA qualquer `password` recebida). Neutro (sem sessão). A senha só nasce depois do link.
  final descartada = 'Descartada#${DateTime.now().microsecondsSinceEpoch}';
  final s = await c.signUp(email: email, password: descartada, data: {'full_name': 'Dart Test', 'type_code': 'super_admin'});
  check('signUp NÃO devolve sessão (neutro)', s.session == null && s.user != null && s.user!.email == email);
  check('signUp não ecoa metadata', (s.user!.userMetadata ?? {}).isEmpty);
  try { await c.signInWithPassword(email: email, password: descartada); check('login com a senha enviada no signUp deve falhar', false); }
  on AuthException catch (e) { check('a senha enviada no signUp NÃO existe -> invalid_credentials (${e.code})', e.code == 'invalid_credentials'); }

  // o link (uso único) vem por e-mail: lê do Mailpit e faz o POST /redeem como o app fará -> sessão LIMITADA
  final ott = await _linkDoEmail(mailpit, email);
  check('e-mail de confirmação com link ott', ott != null);
  final red = await _post('$base/redeem', {'token': ott![0], 'kind': ott[1]});
  check('redeem(confirmation) 200 + password_setup_required', red.status == 200 && red.body['user']?['user_metadata']?['full_name'] == 'Dart Test' && red.body['password_setup_required'] == true && red.body['kind'] == 'confirmation');
  check('redeem 2º uso -> otp_expired', (await _post('$base/redeem', {'token': ott[0], 'kind': ott[1]})).body['error_code'] == 'otp_expired');
  final limitado = red.body['access_token'] as String;
  final lu = await c.getUser(limitado);
  check('getUser com a sessão limitada funciona (o app lê o usuário)', lu.user?.email == email);
  await Future.delayed(const Duration(milliseconds: 1200)); // atraso progressivo (1 s) do par IP+conta
  check('confirmou o e-mail mas ainda sem senha: login -> invalid_credentials', await _loginFalha(c, email, descartada) == 'invalid_credentials');
  final fraca = await _post('$base/password/set', {'password': 'curta'}, bearer: limitado);
  check('password/set senha fraca -> 422 weak_password', fraca.status == 422 && fraca.body['error_code'] == 'weak_password');
  final def = await _post('$base/password/set', {'password': senha}, bearer: limitado);
  check('password/set define a 1ª senha e devolve sessão normal', def.status == 200 && def.body['access_token'] != null && def.body['refresh_token'] != null);
  check('password/set 2ª vez (sessão limitada já morta) -> 403', (await _post('$base/password/set', {'password': 'Outra#Senha99'}, bearer: limitado)).status == 403);
  // receita do E6: adotar a sessão final no cliente
  final ado = await c.setSession(def.body['refresh_token'] as String, accessToken: def.body['access_token'] as String);
  check('setSession(sessão final) adotada pelo gotrue-dart', ado.session != null && c.currentSession?.user.email == email);
  await c.signOut();
  await Future.delayed(const Duration(milliseconds: 2200)); // 2 falhas seguidas => espera de 2 s
  final novo = await c.signInWithPassword(email: email, password: senha);
  check('signInWithPassword depois de definir a senha', novo.session != null && novo.session!.expiresIn == 900);
  check('needs_completion=false no userMetadata', novo.user!.userMetadata?['needs_completion'] == false);

  final u = await c.getUser();
  check('getUser', u.user?.email == email);

  await c.signOut();
  check('signOut limpa a sessao', c.currentSession == null);

  final l = await c.signInWithPassword(email: email, password: senha);
  check('signInWithPassword', l.session != null);

  await Future.delayed(const Duration(milliseconds: 1200)); // atraso progressivo (1 s) do par IP+conta
  try { await c.signInWithPassword(email: email, password: 'errada-errada'); check('senha errada deve falhar', false); }
  on AuthException catch (e) { check('senha errada -> invalid_credentials (code=${e.code}, status=${e.statusCode})', e.code == 'invalid_credentials' && e.statusCode == '400'); }

  await Future.delayed(const Duration(milliseconds: 1200));
  await c.signInWithPassword(email: email, password: senha); // dono entra de novo (zera o atraso)
  final dup = await c.signUp(email: 'dup-${DateTime.now().microsecondsSinceEpoch}@example.fr', password: descartada);
  final dup2 = await _post('$base/signup', {'email': email});
  // o mesmo e-mail cadastrado há < 60 s cai no limite por e-mail (429 igual p/ qualquer endereço); a neutralidade 200 está nos ITs (T19)
  check('signUp repetido do MESMO e-mail: 429 por e-mail (sem revelar nada) ou 200 neutro sem sessão', dup.session == null && ((dup2.status == 429 && dup2.body['error_code'] == 'over_email_send_rate_limit') || (dup2.status == 200 && !dup2.body.containsKey('access_token'))));

  final fracaSignup = await c.signUp(email: 'fraca-${DateTime.now().microsecondsSinceEpoch}@example.fr', password: 'curta');
  check('signUp ignora a senha (nem fraca dá erro: ela nunca é lida)', fracaSignup.session == null);

  final r = await c.refreshSession();
  check('refreshSession rotaciona', r.session != null && r.session!.refreshToken != l.session!.refreshToken);

  await c.resetPasswordForEmail(email);
  check('resetPasswordForEmail 200 neutro', true);
  await c.resetPasswordForEmail('fantasma-${DateTime.now().microsecondsSinceEpoch}@example.fr');
  check('resetPasswordForEmail conta inexistente tambem 200', true);

  final up = await c.updateUser(UserAttributes(data: {'full_name': 'Outro'}));
  check('updateUser(data) so nome', up.user?.userMetadata?['full_name'] == 'Outro');

  await c.signOut(scope: SignOutScope.global);
  print('RESUMO ok=$ok falhas=$falhas');
  exit(falhas == 0 ? 0 : 1);
}

class _Mem implements GotrueAsyncStorage {
  final _m = <String, String>{};
  @override Future<String?> getItem({required String key}) async => _m[key];
  @override Future<void> removeItem({required String key}) async => _m.remove(key);
  @override Future<void> setItem({required String key, required String value}) async => _m[key] = value;
}

class _Resp { final int status; final Map<String, dynamic> body; _Resp(this.status, this.body); }

Future<String?> _loginFalha(GoTrueClient c, String email, String senha) async {
  try { await c.signInWithPassword(email: email, password: senha); return null; }
  on AuthException catch (e) { return e.code; }
}

Future<_Resp> _post(String url, Map<String, dynamic> body, {String? bearer}) async {
  final c = HttpClient();
  final rq = await c.postUrl(Uri.parse(url));
  rq.headers.set('content-type', 'application/json');
  rq.headers.set('apikey', 'anon-key-de-teste');
  if (bearer != null) rq.headers.set('authorization', 'Bearer $bearer');
  rq.write(jsonEncode(body));
  final rs = await rq.close();
  final txt = await rs.transform(utf8.decoder).join();
  c.close();
  return _Resp(rs.statusCode, txt.isEmpty ? {} : jsonDecode(txt) as Map<String, dynamic>);
}

/// Procura no Mailpit o último e-mail para [email] e devolve [token, kind] do link `?ott=…&k=…`.
Future<List<String>?> _linkDoEmail(String mailpit, String email) async {
  final c = HttpClient();
  for (var i = 0; i < 20; i++) {
    final r = await (await c.getUrl(Uri.parse('$mailpit/search?query=to:$email'))).close();
    final lista = jsonDecode(await r.transform(utf8.decoder).join())['messages'] as List;
    if (lista.isNotEmpty) {
      final m = await (await c.getUrl(Uri.parse('$mailpit/message/${lista.first['ID']}'))).close();
      final texto = jsonDecode(await m.transform(utf8.decoder).join())['Text'] as String;
      final mt = RegExp(r'ott=([A-Za-z0-9_-]+)&k=([a-z_]+)').firstMatch(texto);
      c.close();
      return mt == null ? null : [mt.group(1)!, mt.group(2)!];
    }
    await Future.delayed(const Duration(milliseconds: 250));
  }
  c.close();
  return null;
}
