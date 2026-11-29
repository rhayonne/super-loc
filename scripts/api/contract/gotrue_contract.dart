import 'dart:io';
import 'package:gotrue/gotrue.dart';

// Contrato: o gotrue-dart REAL (2.27.3) contra o backend Java. Imprime só status/códigos, nunca tokens.
// Uso: dart run gotrue_contract.dart http://127.0.0.1:54430/auth/v1 [implicit]   (padrão: PKCE, o modo do supabase_flutter 2.x)
Future<void> main(List<String> args) async {
  final base = args[0]; // http://127.0.0.1:54430/auth/v1
  final email = 'dart-${DateTime.now().microsecondsSinceEpoch}@example.fr';
  const senha = 'Sup3rSecret!xyz';
  final c = GoTrueClient(url: base, headers: {'apikey': 'anon-key-de-teste'}, asyncStorage: _Mem(), flowType: args.length > 1 && args[1] == 'implicit' ? AuthFlowType.implicit : AuthFlowType.pkce);
  var ok = 0, falhas = 0;
  void check(String nome, bool cond) { if (cond) { ok++; print('OK   $nome'); } else { falhas++; print('FALHA $nome'); } }

  final s = await c.signUp(email: email, password: senha, data: {'full_name': 'Dart Test', 'type_code': 'super_admin'});
  check('signUp devolve sessao', s.session != null && s.user != null && s.session!.accessToken.isNotEmpty);
  check('user.userMetadata.full_name', s.user!.userMetadata?['full_name'] == 'Dart Test');
  check('needs_completion=false no userMetadata', s.user!.userMetadata?['needs_completion'] == false);
  check('expiresIn=900', s.session!.expiresIn == 900);

  final u = await c.getUser();
  check('getUser', u.user?.email == email);

  await c.signOut();
  check('signOut limpa a sessao', c.currentSession == null);

  final l = await c.signInWithPassword(email: email, password: senha);
  check('signInWithPassword', l.session != null);

  try { await c.signInWithPassword(email: email, password: 'errada-errada'); check('senha errada deve falhar', false); }
  on AuthException catch (e) { check('senha errada -> invalid_credentials (code=${e.code}, status=${e.statusCode})', e.code == 'invalid_credentials' && e.statusCode == '400'); }

  try { await c.signUp(email: email, password: senha); check('duplicado deve falhar', false); }
  on AuthException catch (e) { check('duplicado -> user_already_exists (${e.statusCode})', e.code == 'user_already_exists'); }

  try { await c.signUp(email: 'fraca-${DateTime.now().microsecondsSinceEpoch}@example.fr', password: 'curta'); check('senha fraca deve falhar', false); }
  on AuthWeakPasswordException catch (e) { check('senha fraca -> AuthWeakPasswordException reasons=${e.reasons}', e.reasons.contains('length')); }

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
