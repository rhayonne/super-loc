import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitafrance/config/env_config.dart';
import 'package:habitafrance/data/cache/data_cache.dart';
import 'package:habitafrance/data/cache/realtime_service.dart';
import 'package:habitafrance/data/cache/realtime_sse_client.dart';

import 'fake_realtime_rig.dart';

/// `RealtimeService` (E9b) : mesmo comportement observable au-dessus d'un flux
/// SSE factice — invalidation du cache + révisions — et régression des cibles
/// Supabase (tables suivies, disponibilité).
final url = Uri.parse('http://gw.test/realtime/v1/stream');

class Rig {
  final timers = FakeTimers();
  final server = FakeServer();
  final stops = <RealtimeStopReason>[];
  String? token = 'tok-1';
  late final RealtimeService service;
  RealtimeSseClient? lastClient;

  Rig() {
    service = RealtimeService.custom(
      connect: (onSignal, onStopped) {
        return lastClient = RealtimeSseClient(
          url: url,
          tokenProvider: () async => token,
          onSignal: onSignal,
          onStopped: (r) {
            stops.add(r);
            onStopped(r);
          },
          clientFactory: server.clientFactory,
          timerFactory: timers.create,
          now: timers.now,
          random: FixedRandom(1),
        );
      },
    );
  }

  Future<void> settle() => FakeTimers.settle();
}

int v(ValueNotifier<int> n) => n.value;

void main() {
  setUp(() => DataCache.instance.clear());

  group('invalidação + revisões (alvo pg, fluxo SSE)', () {
    test('change Messages → só `messages:` é invalidado; revisão global e '
        'da entidade sobem 1 vez; as outras entidades não mexem', () async {
      final r = Rig();
      final c = r.server.add(Conn());
      r.service.start();
      await r.settle();
      c.ready(resumed: true); // não invalida nada
      await r.settle();
      await DataCache.instance.get<int>('messages:demande:1', () async => 1);
      await DataCache.instance.get<int>('notifications:u1', () async => 1);
      await DataCache.instance.get<int>('demandes:u1', () async => 1);
      final g0 = v(r.service.revision);
      final m0 = v(r.service.entityRevision('messages'));
      final n0 = v(r.service.entityRevision('notifications'));

      c.change('Messages', 'e.1');
      await r.settle();

      expect(v(r.service.revision), g0 + 1);
      expect(v(r.service.entityRevision('messages')), m0 + 1);
      expect(v(r.service.entityRevision('notifications')), n0);
      // Cache : messages relido (novo fetch), os outros servidos do cache.
      var fetched = 0;
      await DataCache.instance.get<int>('messages:demande:1', () async => ++fetched);
      await DataCache.instance.get<int>('notifications:u1', () async => ++fetched);
      await DataCache.instance.get<int>('demandes:u1', () async => ++fetched);
      expect(fetched, 1);
      await r.service.stop();
    });

    test('as 3 tabelas → os mesmos prefixos/entidades do Supabase', () async {
      final r = Rig();
      final c = r.server.add(Conn());
      r.service.start();
      await r.settle();
      c.ready(resumed: true);
      await r.settle();
      for (final (table, entity) in [
        ('Notifications', 'notifications'),
        ('Demandes_Contact', 'demandes'),
        ('Messages', 'messages'),
      ]) {
        final before = v(r.service.entityRevision(entity));
        c.change(table, 'e.$table');
        await r.settle();
        expect(v(r.service.entityRevision(entity)), before + 1, reason: table);
      }
      await r.service.stop();
    });

    test('tabela desconhecida e `bye` não mexem em nada', () async {
      final r = Rig();
      final c = r.server.add(Conn());
      r.service.start();
      await r.settle();
      c.ready(resumed: true);
      await r.settle();
      final g0 = v(r.service.revision);
      c.change('Outra', 'e.1');
      c.frame('event: truc\ndata: {}\n\n');
      await r.settle();
      expect(v(r.service.revision), g0);
      await r.service.stop();
    });

    test('ready resumed:false e resync → os 3 prefixos, revisão GLOBAL uma só '
        'vez (a tela não recarrega 3×) e cada entidade uma vez', () async {
      for (final trigger in ['ready', 'resync']) {
        final r = Rig();
        final c = r.server.add(Conn());
        r.service.start();
        await r.settle();
        if (trigger == 'ready') {
          c.ready(resumed: false);
        } else {
          c.ready(resumed: true);
          await r.settle();
        }
        await r.settle();
        final base = trigger == 'ready' ? 0 : 0;
        final g0 = v(r.service.revision);
        final e0 = [
          for (final e in ['messages', 'notifications', 'demandes'])
            v(r.service.entityRevision(e)),
        ];
        if (trigger == 'resync') {
          c.resync();
          await r.settle();
          expect(v(r.service.revision), g0 + 1, reason: trigger);
        } else {
          expect(g0, base + 1, reason: 'ready:false = 1 só incremento global');
        }
        final after = [
          for (final e in ['messages', 'notifications', 'demandes'])
            v(r.service.entityRevision(e)),
        ];
        for (var i = 0; i < 3; i++) {
          expect(
            after[i] - e0[i],
            trigger == 'resync' ? 1 : 0,
            reason: '$trigger #$i',
          );
          expect(after[i], 1, reason: '$trigger #$i (1 incremento no total)');
        }
        await r.service.stop();
      }
    });

    test('ready resumed:true → NÃO invalida (o servidor reenviou o que faltava)',
        () async {
      final r = Rig();
      final c = r.server.add(Conn());
      r.service.start();
      await r.settle();
      final g0 = v(r.service.revision);
      c.ready(resumed: true);
      await r.settle();
      expect(v(r.service.revision), g0);
      await r.service.stop();
    });
  });

  group('ciclo de vida', () {
    test('start() é idempotente ; stop() fecha o fluxo, limpa o cache e a '
        'revisão deixa de subir', () async {
      final r = Rig();
      final c = r.server.add(Conn());
      r.service.start();
      r.service.start();
      await r.settle();
      expect(r.server.requests, hasLength(1));
      c.ready(resumed: true);
      await r.settle();
      await DataCache.instance.get<int>('messages:x', () async => 1);
      await r.service.stop();
      expect(c.bodyCancelled, isTrue);
      expect(r.server.clientsClosed, 1);
      var fetched = 0;
      await DataCache.instance.get<int>('messages:x', () async => ++fetched);
      expect(fetched, 1); // o cache foi limpo
      final g = v(r.service.revision);
      c.change('Messages', 'tarde');
      await r.settle();
      expect(v(r.service.revision), g);
    });

    test('stop() + start() de novo (novo login) reabre uma conexão limpa',
        () async {
      final r = Rig();
      r.server.add(Conn());
      final c2 = r.server.add(Conn());
      r.service.start();
      await r.settle();
      await r.service.stop();
      r.service.start();
      await r.settle();
      expect(r.server.requests, hasLength(2));
      await c2.close();
      await r.service.stop();
    });

    test('sem sessão (ou sessão limitada) → nenhuma requisição e o serviço '
        'volta ao estado « parado » (um start() posterior tenta de novo)',
        () async {
      final r = Rig();
      r.token = null;
      r.service.start();
      await r.settle();
      expect(r.server.requests, isEmpty);
      expect(r.stops, [RealtimeStopReason.noSession]);
      r.token = 'tok-1';
      r.server.add(Conn());
      r.service.start();
      await r.settle();
      expect(r.server.requests, hasLength(1));
      await r.service.stop();
    });

    test('token renovado (onTokenRefreshed) → reabre na hora com o token novo',
        () async {
      final r = Rig();
      final c1 = r.server.add(Conn());
      final c2 = r.server.add(Conn());
      r.service.start();
      await r.settle();
      c1.ready(resumed: true);
      await r.settle();
      r.token = 'tok-renovado';
      r.service.onTokenRefreshed();
      await r.settle();
      expect(r.server.requests, hasLength(2));
      expect(r.server.requests[1].headers['Authorization'], 'Bearer tok-renovado');
      await c2.close();
      await r.service.stop();
    });
  });

  group('regressão — alvos Supabase intactos', () {
    test('tabelas suivies = as 3 da publicação supabase_realtime, mesmos préfixos',
        () {
      expect(RealtimeService.supabaseTables, {
        'Demandes_Contact': CacheKeys.demandes,
        'Notifications': CacheKeys.notifications,
        'Messages': CacheKeys.messages,
      });
    });

    test('transporte por alvo: pg → SSE ; local/online/cloud → Supabase', () {
      expect(RealtimeService.transportFor(DbTarget.pg), RealtimeTransport.sse);
      for (final t in [DbTarget.local, DbTarget.online, DbTarget.cloud]) {
        expect(RealtimeService.transportFor(t), RealtimeTransport.supabase,
            reason: '$t');
      }
    });

    test('disponível em todos os alvos (enabled && EnvConfig.realtimeAvailable)',
        () {
      for (final t in ['local', 'online', 'cloud', 'pg']) {
        dotenv.loadFromString(envString: 'DB_TARGET=$t');
        expect(EnvConfig.realtimeAvailable, isTrue, reason: t);
        expect(RealtimeService.available, isTrue, reason: t);
      }
      RealtimeService.enabled = false;
      addTearDown(() => RealtimeService.enabled = true);
      expect(RealtimeService.available, isFalse);
    });

    test('URL do fluxo = <SUPA_URL_PG>/realtime/v1/stream (sem « // »)', () {
      expect(
        RealtimeService.streamUrlFor('http://127.0.0.1:54431/'),
        Uri.parse('http://127.0.0.1:54431/realtime/v1/stream'),
      );
      expect(
        RealtimeService.streamUrlFor('http://127.0.0.1:54431'),
        Uri.parse('http://127.0.0.1:54431/realtime/v1/stream'),
      );
    });
  });
}
