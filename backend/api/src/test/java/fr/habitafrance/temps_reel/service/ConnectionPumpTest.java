package fr.habitafrance.temps_reel.service;

import static fr.habitafrance.temps_reel.service.Fakes.who;
import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.temps_reel.model.ByeFrame;
import fr.habitafrance.temps_reel.model.ChangeFrame;
import fr.habitafrance.temps_reel.model.ClientEvent;
import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.Frame;
import fr.habitafrance.temps_reel.model.HeartbeatFrame;
import fr.habitafrance.temps_reel.model.Operation;
import fr.habitafrance.temps_reel.model.ReadyFrame;
import fr.habitafrance.temps_reel.model.Resume;
import fr.habitafrance.temps_reel.model.ResyncFrame;
import fr.habitafrance.temps_reel.model.ResyncReason;
import fr.habitafrance.temps_reel.service.Fakes.RecordingSink;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

@Timeout(20)
class ConnectionPumpTest {
  private final UUID user = UUID.randomUUID();
  private final UUID session = UUID.randomUUID();

  private ConnectionPump pump(int capacity, long heartbeatMillis, Instant exp) {
    return new ConnectionPump(
        who(user, session, exp), capacity, Duration.ofMillis(heartbeatMillis), Clock.systemUTC());
  }

  private static ClientEvent ce(long id) {
    return new ClientEvent(Entite.MESSAGES, Operation.INSERT, id);
  }

  private static Thread run(ConnectionPump p, RecordingSink sink, Resume resume) {
    return Thread.ofVirtual().start(() -> p.run(sink, resume));
  }

  private static void until(java.util.function.BooleanSupplier c) throws InterruptedException {
    long limit = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
    while (!c.getAsBoolean() && System.nanoTime() < limit) {
      Thread.sleep(5);
    }
    assertThat(c.getAsBoolean()).as("condicao esperada").isTrue();
  }

  @Test
  void abre_com_ready_e_entrega_na_ordem() throws Exception {
    ConnectionPump p = pump(8, 5_000, Instant.now().plusSeconds(60));
    p.onChange(new EventId("e", 1), ce(1));
    p.onChange(new EventId("e", 2), ce(2));
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.FRESH);
    until(() -> sink.frames.size() >= 3);
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.frames.get(0)).isInstanceOf(ReadyFrame.class);
    assertThat(sink.frames.get(1)).isInstanceOf(ChangeFrame.class);
    assertThat(sink.wires().get(2)).startsWith("id: e.2\n");
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.SERVER_SHUTDOWN));
    assertThat(((ReadyFrame) sink.frames.get(0)).toWire()).contains("\"heartbeat_seconds\":5");
  }

  @Test
  void ocioso_manda_heartbeat() throws Exception {
    ConnectionPump p = pump(8, 30, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.FRESH);
    until(() -> sink.frames.stream().filter(f -> f instanceof HeartbeatFrame).count() >= 3);
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
  }

  @Test
  void fila_cheia_descarta_tudo_e_manda_um_unico_resync() throws Exception {
    ConnectionPump p = pump(2, 5_000, Instant.now().plusSeconds(60));
    for (int i = 1; i <= 10; i++) {
      p.onChange(new EventId("e", i), ce(i)); // ninguem esta lendo: estoura
    }
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.FRESH);
    until(() -> sink.frames.size() >= 2);
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.frames.get(0)).isInstanceOf(ReadyFrame.class);
    long resyncs = sink.frames.stream().filter(f -> f instanceof ResyncFrame).count();
    assertThat(resyncs).isGreaterThanOrEqualTo(1);
    assertThat(sink.wires().get(1)).contains("overflow");
  }

  @Test
  void cliente_lento_nao_bloqueia_quem_publica() throws Exception {
    ConnectionPump p = pump(16, 5_000, Instant.now().plusSeconds(60));
    CountDownLatch travado = new CountDownLatch(1);
    CountDownLatch dentro = new CountDownLatch(1);
    RecordingSink lento =
        new RecordingSink() {
          @Override
          public void send(Frame frame) {
            dentro.countDown();
            try {
              travado.await();
            } catch (InterruptedException e) {
              Thread.currentThread().interrupt();
            }
            super.send(frame);
          }
        };
    Thread t = run(p, lento, Resume.FRESH);
    dentro.await(); // o escritor esta preso dentro de send()
    long t0 = System.nanoTime();
    for (int i = 1; i <= 100_000; i++) {
      p.onChange(new EventId("e", i), ce(i)); // nunca pode bloquear
    }
    long ms = (System.nanoTime() - t0) / 1_000_000;
    assertThat(ms).as("100k publicacoes com o cliente travado").isLessThan(2_000);
    travado.countDown();
    until(() -> lento.frames.stream().anyMatch(f -> f instanceof ResyncFrame));
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
  }

  @Test
  void token_vencido_fecha_com_bye() throws Exception {
    ConnectionPump p = pump(8, 5_000, Instant.now().minusSeconds(1));
    RecordingSink sink = new RecordingSink();
    p.run(sink, Resume.FRESH);
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.TOKEN_EXPIRED));
    assertThat(p.closing()).contains(CloseReason.TOKEN_EXPIRED);
  }

  @Test
  void token_que_vence_durante_a_espera_fecha_na_hora() throws Exception {
    ConnectionPump p = pump(8, 60_000, Instant.now().plusMillis(150));
    RecordingSink sink = new RecordingSink();
    long t0 = System.nanoTime();
    p.run(sink, Resume.FRESH); // heartbeat de 60 s NAO pode atrasar o fechamento
    long ms = (System.nanoTime() - t0) / 1_000_000;
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.TOKEN_EXPIRED));
    assertThat(ms).isLessThan(2_000);
  }

  @Test
  void sessao_encerrada_fecha_com_o_motivo() throws Exception {
    ConnectionPump p = pump(8, 5_000, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.FRESH);
    until(() -> !sink.frames.isEmpty());
    p.close(CloseReason.SESSION_ENDED);
    p.close(CloseReason.SERVER_SHUTDOWN); // o primeiro motivo vale
    t.join();
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.SESSION_ENDED));
    assertThat(p.closing()).contains(CloseReason.SESSION_ENDED);
  }

  @Test
  void cliente_que_sumiu_encerra_a_execucao_sem_erro() throws Exception {
    ConnectionPump p = pump(8, 20, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    sink.failAfter = 1; // aceita o ready e depois "cai"
    Thread t = run(p, sink, Resume.FRESH);
    t.join(); // o proximo heartbeat falha e a thread termina
    assertThat(sink.frames).hasSize(1);
  }

  @Test
  void resync_da_fonte_vai_no_lugar_do_atraso() throws Exception {
    ConnectionPump p = pump(8, 5_000, Instant.now().plusSeconds(60));
    p.onChange(new EventId("e", 1), ce(1));
    p.onResync(
        ResyncReason.SOURCE_LOST); // o que estava na fila e descartado: o cliente vai reler tudo
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.LOST);
    until(() -> sink.frames.size() >= 2);
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.wires().get(1)).contains("source_lost");
    assertThat(sink.frames.stream().anyMatch(f -> f instanceof ChangeFrame)).isFalse();
  }

  @Test
  void thread_interrompida_encerra_a_execucao_e_preserva_o_sinal() throws Exception {
    ConnectionPump p = pump(8, 60_000, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    java.util.concurrent.atomic.AtomicBoolean sinalPreservado =
        new java.util.concurrent.atomic.AtomicBoolean();
    Thread t =
        Thread.ofVirtual()
            .start(
                () -> {
                  p.run(sink, Resume.FRESH);
                  sinalPreservado.set(Thread.currentThread().isInterrupted());
                });
    until(() -> !sink.frames.isEmpty()); // já está esperando na fila
    t.interrupt();
    t.join();
    assertThat(sinalPreservado).isTrue();
  }

  @Test
  void depois_de_fechar_nada_mais_entra_na_fila() throws Exception {
    ConnectionPump p = pump(8, 5_000, Instant.now().plusSeconds(60));
    p.close(CloseReason.SESSION_ENDED);
    p.onChange(new EventId("e", 1), ce(1));
    p.onResync(ResyncReason.SOURCE_LOST);
    RecordingSink sink = new RecordingSink();
    p.run(sink, Resume.FRESH);
    assertThat(sink.frames).hasSize(2); // ready + bye, nada no meio
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.SESSION_ENDED));
  }

  @Test
  void heartbeat_e_sondado_uma_segunda_vez_logo_em_seguida() throws Exception {
    ConnectionPump p = pump(8, 400, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    Thread t = run(p, sink, Resume.FRESH);
    // ready, depois HB (aos 400 ms) e a sonda (200 ms depois) — antes do 2º período inteiro
    until(() -> sink.frames.stream().filter(f -> f instanceof HeartbeatFrame).count() >= 2);
    long t0 = System.nanoTime();
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(sink.frames.get(1)).isInstanceOf(HeartbeatFrame.class);
    assertThat(sink.frames.get(2)).isInstanceOf(HeartbeatFrame.class);
    assertThat(sink.frames.getLast()).isEqualTo(new ByeFrame(CloseReason.SERVER_SHUTDOWN));
    assertThat((System.nanoTime() - t0) / 1_000_000).isLessThan(3_000);
  }

  @Test
  void cliente_que_sumiu_e_descoberto_na_sonda_sem_esperar_outro_periodo() throws Exception {
    ConnectionPump p = pump(8, 2_000, Instant.now().plusSeconds(60));
    RecordingSink sink = new RecordingSink();
    sink.failAfter = 2; // ready + 1º heartbeat passam (o RST ainda não voltou); a sonda falha
    long t0 = System.nanoTime();
    p.run(sink, Resume.FRESH);
    long ms = (System.nanoTime() - t0) / 1_000_000;
    assertThat(sink.frames).hasSize(2);
    // 1 período + sonda ≈ 2,2 s; sem a sonda seriam 2 períodos ≥ 4 s: o teto separa os dois com
    // folga
    assertThat(ms).as("1 período + sonda, não 2 períodos").isBetween(1_500L, 3_500L);
  }

  @Test
  void evento_logo_apos_o_heartbeat_serve_de_sonda() throws Exception {
    ConnectionPump[] ref = new ConnectionPump[1];
    RecordingSink sink =
        new RecordingSink() {
          @Override
          public void send(Frame frame) {
            super.send(frame);
            if (frame instanceof HeartbeatFrame && frames.size() == 2) {
              // determinístico: o evento já está na fila quando o pump volta a esperar a sonda
              ref[0].onChange(new EventId("e", 1), ce(1));
            }
          }
        };
    ConnectionPump p = pump(8, 2_000, Instant.now().plusSeconds(60));
    ref[0] = p;
    Thread t = run(p, sink, Resume.FRESH);
    until(() -> sink.frames.stream().anyMatch(f -> f instanceof ChangeFrame));
    Thread.sleep(300); // a sonda (200 ms) NÃO manda um 2º heartbeat: o evento já fez esse papel
    long hbs = sink.frames.stream().filter(f -> f instanceof HeartbeatFrame).count();
    p.close(CloseReason.SERVER_SHUTDOWN);
    t.join();
    assertThat(hbs).isEqualTo(1);
  }

  @Test
  void identifica_dono_e_sessao() {
    ConnectionPump p = pump(8, 5_000, Instant.now().plusSeconds(60));
    assertThat(p.userId()).isEqualTo(user);
    assertThat(p.sessionRef().session()).isEqualTo(session);
    assertThat(p.sessionRef().user()).isEqualTo(user);
    assertThat(p.closing()).isEmpty();
  }
}
