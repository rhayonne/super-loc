import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/cache/sse_frame_parser.dart';

/// Parser SSE (E9b) — pur, sans réseau : on lui donne des morceaux d'octets
/// comme le `fetch`/`HttpClient` les livre (coupés n'importe où).
Future<List<SseFrame>> parse(List<List<int>> chunks) =>
    parseSse(Stream.fromIterable(chunks)).toList();

List<int> b(String s) => utf8.encode(s);

void main() {
  test('un quadro simple : event + data + id', () async {
    final f = await parse([
      b('id: k2x9p.41\nevent: change\ndata: {"table":"Messages"}\n\n'),
    ]);
    expect(f, hasLength(1));
    expect(f.single.event, 'change');
    expect(f.single.id, 'k2x9p.41');
    expect(f.single.data, '{"table":"Messages"}');
  });

  test('sans « event: » le type est « message » (défaut de la spec)', () async {
    final f = await parse([b('data: x\n\n')]);
    expect(f.single.event, 'message');
  });

  test('data multiligne : lignes jointes par « \\n » ; un seul espace retiré',
      () async {
    final f = await parse([b('event: x\ndata: a\ndata:  b\ndata:c\n\n')]);
    expect(f.single.data, 'a\n b\nc');
  });

  test('commentaires (heartbeat « : hb ») ignorés, sans produire de quadro',
      () async {
    final f = await parse([b(': hb\n\n: hb\n'), b('event: ready\ndata: {}\n\n')]);
    expect(f, hasLength(1));
    expect(f.single.event, 'ready');
  });

  test('un commentaire au milieu d\'un quadro ne le casse pas', () async {
    final f = await parse([b('event: change\n: hb\ndata: 1\n\n')]);
    expect(f.single.event, 'change');
    expect(f.single.data, '1');
  });

  test('CRLF et CR seul sont des fins de ligne valides', () async {
    final f = await parse([b('event: a\r\ndata: 1\r\n\r\nevent: b\rdata: 2\r\r')]);
    expect(f.map((e) => e.event), ['a', 'b']);
    expect(f.map((e) => e.data), ['1', '2']);
  });

  test('coupé au milieu d\'une ligne, d\'un CRLF et entre deux quadros',
      () async {
    final all = b('retry: 3000\nevent: ready\ndata: {"a":1}\n\n'
        'id: e.1\r\nevent: change\r\ndata: {"b":2}\r\n\r\n');
    for (var cut = 1; cut < all.length; cut++) {
      final f = await parse([all.sublist(0, cut), all.sublist(cut)]);
      expect(f.map((e) => e.event), ['ready', 'change'], reason: 'cut=$cut');
      expect(f.last.id, 'e.1', reason: 'cut=$cut');
      expect(f.last.data, '{"b":2}', reason: 'cut=$cut');
    }
  });

  test('octet par octet', () async {
    final all = b('event: change\ndata: {"t":"é€"}\n\n');
    final f = await parse([for (final x in all) [x]]);
    expect(f.single.data, '{"t":"é€"}');
  });

  test('un caractère UTF-8 multi-octets coupé entre deux morceaux', () async {
    final all = b('event: m\ndata: é€😀\n\n');
    for (var cut = 1; cut < all.length; cut++) {
      final f = await parse([all.sublist(0, cut), all.sublist(cut)]);
      expect(f.single.data, 'é€😀', reason: 'cut=$cut');
    }
  });

  test('retry: lu comme entier ; valeur invalide ignorée', () async {
    final f = await parse([b('retry: 3000\ndata: x\n\nretry: abc\ndata: y\n\n')]);
    expect(f[0].retry, 3000);
    expect(f[1].retry, isNull);
  });

  test('« id » avec NUL est ignoré ; « id: » vide efface l\'id du quadro',
      () async {
    final f = await parse([b('id: a\u0000b\ndata: x\n\nid:\ndata: y\n\n')]);
    expect(f[0].id, isNull);
    expect(f[1].id, '');
  });

  test('un quadro sans data n\'est pas livré (spec) ; ligne sans « : » = champ vide',
      () async {
    final f = await parse([b('event: change\n\ndata\n\n')]);
    // 1er : pas de data → ignoré ; 2e : « data » sans « : » → data vide → livré.
    expect(f, hasLength(1));
    expect(f.single.data, '');
  });

  test('quadro inachevé à la fin du flux : jeté (pas de ligne vide finale)',
      () async {
    final f = await parse([b('event: change\ndata: {"x":1}\n')]);
    expect(f, isEmpty);
  });

  test('BOM UTF-8 en tête ignoré', () async {
    final f = await parse([
      [0xEF, 0xBB, 0xBF, ...b('event: ready\ndata: {}\n\n')],
    ]);
    expect(f.single.event, 'ready');
  });

  test('champs inconnus ignorés', () async {
    final f = await parse([b('foo: bar\nevent: a\ndata: 1\n\n')]);
    expect(f.single.event, 'a');
  });

  test('l\'erreur du flux d\'octets est propagée (le client la traite)',
      () async {
    final c = StreamController<List<int>>();
    final out = <SseFrame>[];
    final done = Completer<Object>();
    parseSse(c.stream).listen(out.add, onError: done.complete);
    c.add(b('event: a\ndata: 1\n\n'));
    c.addError(StateError('coupé'));
    expect(await done.future, isA<StateError>());
    expect(out, hasLength(1));
    await c.close();
  });
}
