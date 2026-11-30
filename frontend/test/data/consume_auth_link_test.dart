import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/datasources/pg_auth_flow.dart';
import 'package:habitafrance/data/models/auth_link.dart';

void main() {
  setUp(AuthLink.debugReset);

  test('retire ott/k de l\'URL AVANT de poster le jeton', () async {
    final ordre = <String>[];
    final out = await consumeAuthLink(
      Uri.parse('http://localhost:44785/?recovery=1&ott=abc&k=recovery'),
      replaceUrl: (u) {
        expect(u.toString(), isNot(contains('abc')));
        ordre.add('url');
      },
      redeem: (l) async {
        ordre.add('redeem:${l.token}');
        return const RedeemOutcome.expired();
      },
    );
    expect(ordre, ['url', 'redeem:abc']);
    expect(out!.status, RedeemStatus.expired);
  });

  test('o mesmo jeton só é postado uma vez (rebuild / initState repetido)',
      () async {
    var chamadas = 0;
    Future<RedeemOutcome> redeem(AuthLink l) async {
      chamadas++;
      return const RedeemOutcome.expired();
    }

    final u = Uri.parse('http://x/?ott=abc&k=confirmation');
    await consumeAuthLink(u, replaceUrl: (_) {}, redeem: redeem);
    final segundo = await consumeAuthLink(u, replaceUrl: (_) {}, redeem: redeem);
    expect(chamadas, 1);
    expect(segundo, isNull);
  });

  test('URL sem lien : nada a fazer, URL intacta', () async {
    var tocou = false;
    final out = await consumeAuthLink(
      Uri.parse('http://x/?tour=abc'),
      replaceUrl: (_) => tocou = true,
      redeem: (_) async => throw StateError('não devia chamar'),
    );
    expect(out, isNull);
    expect(tocou, isFalse);
  });
}
