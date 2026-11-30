import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_refresh_mixin.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/cache/realtime_sse_client.dart';

import 'fake_realtime_rig.dart';

/// Cadeia completa do rafraîchissement automático (E9b), com um fluxo SSE
/// FALSO : bytes SSE → `RealtimeSseClient` → `RealtimeService` (invalidação do
/// cache + revisões) → `RealtimeRefreshMixin` → a tela recarrega e mostra a
/// nova mensagem, sem ação do usuário.
///
/// A tela de sonda replica o contrato da `MessagerieView`
/// (`RealtimeRefreshMixin`, `watchedEntities = {'demandes','messages'}`,
/// leitura via `DataCache`) — a `MessagerieView` real puxa datasources
/// Supabase e não se monta num teste sem backend.
final url = Uri.parse('http://gw.test/realtime/v1/stream');

class FakeBackend {
  final messages = <String>['Bonjour'];
  int reads = 0;
}

class Probe extends StatefulWidget {
  final FakeBackend backend;
  const Probe(this.backend, {super.key});
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> with RealtimeRefreshMixin {
  List<String> _shown = const [];

  @override
  Set<String> get watchedEntities => {'demandes', 'messages'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void onRealtimeChange() => _load();

  Future<void> _load() async {
    final r = await DataCache.instance.get<List<String>>(
      'messages:demande:1',
      () async {
        widget.backend.reads++;
        return List.of(widget.backend.messages);
      },
    );
    if (mounted) setState(() => _shown = r);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(children: [for (final m in _shown) Text(m)]),
  );
}

void main() {
  testWidgets('um message inserido por OUTRA conta aparece sozinho; uma '
      'notificação não faz a tela recarregar', (tester) async {
    DataCache.instance.clear();
    final timers = FakeTimers();
    final server = FakeServer();
    final backend = FakeBackend();
    final service = RealtimeService.custom(
      connect: (onSignal, onStopped) => RealtimeSseClient(
        url: url,
        tokenProvider: () async => 'tok',
        onSignal: onSignal,
        onStopped: onStopped,
        clientFactory: server.clientFactory,
        timerFactory: timers.create,
        now: timers.now,
        random: FixedRandom(1),
      ),
    );
    RealtimeService.debugInstance = service;
    addTearDown(() => RealtimeService.debugInstance = null);
    final conn = server.add(Conn());

    Future<void> net() async {
      await tester.runAsync(FakeTimers.settle);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
    }

    await tester.pumpWidget(Probe(backend));
    await net();
    service.start();
    await net();
    conn.ready(resumed: true);
    await net();
    expect(find.text('Bonjour'), findsOneWidget);
    final reads0 = backend.reads;

    // A outra conta escreve (o dado muda no banco) e o servidor avisa.
    backend.messages.add('Nouveau message');
    conn.change('Messages', 'e.1');
    await net();
    expect(find.text('Nouveau message'), findsOneWidget);
    expect(backend.reads, reads0 + 1);

    // Uma notificação NÃO pertence às entidades observadas → mesma revisão
    // global sobe (a tela observa várias entidades), mas o cache de mensagens
    // não é invalidado → nenhuma releitura de mensagens.
    final reads1 = backend.reads;
    conn.change('Notifications', 'e.2');
    await net();
    expect(backend.reads, reads1);

    await tester.runAsync(service.stop);
    await tester.pumpWidget(const SizedBox());
  });
}
