package fr.habitafrance.temps_reel.repository;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.support.World;
import fr.habitafrance.temps_reel.config.RealtimeProperties;
import java.sql.SQLException;
import java.time.Duration;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * A escuta REAL no sandbox: NOTIFY chega, o backend do Postgres morre e ela volta, e o banco fora
 * não derruba nada.
 */
@Timeout(60)
class PostgresEventSourceIT {
  private final RealtimeProperties props =
      new RealtimeProperties(5, 1000, 20, 64, 1000, 30, 100, 400, 1);
  private final String app = "it-listen-" + UUID.randomUUID().toString().substring(0, 8);
  private JdbcClient admin;
  private PostgresEventSource source;
  private final Collector listener = new Collector();

  static final class Collector implements SourceListener {
    final List<String> payloads = new CopyOnWriteArrayList<>();
    final AtomicInteger gaps = new AtomicInteger();
    volatile boolean failNext;

    @Override
    public void onPayload(String payload) {
      if (failNext) {
        failNext = false;
        throw new IllegalStateException("ouvinte quebrado");
      }
      payloads.add(payload);
    }

    @Override
    public void onGap() {
      gaps.incrementAndGet();
    }
  }

  @BeforeEach
  void abre() {
    admin = new World(null).admin();
    source =
        new PostgresEventSource(
            new JdbcListenConnectionFactory(
                System.getenv("DB_URL"),
                System.getenv("DB_USER"),
                System.getenv("DB_PASSWORD"),
                app),
            props);
  }

  @AfterEach
  void fecha() {
    source.stop();
  }

  private void until(BooleanSupplier c, Duration timeout) throws InterruptedException {
    long limit = System.nanoTime() + timeout.toNanos();
    while (!c.getAsBoolean() && System.nanoTime() < limit) {
      Thread.sleep(20);
    }
    assertThat(c.getAsBoolean()).as("condição esperada").isTrue();
  }

  private void notifica(String payload) {
    admin.sql("select pg_notify('app_realtime', :p)").param("p", payload).query().listOfRows();
  }

  private int backends() {
    return admin
        .sql("select count(*) from pg_stat_activity where application_name = :a")
        .param("a", app)
        .query(Integer.class)
        .single();
  }

  @Test
  void recebe_o_payload_cru_e_so_do_canal_dele() throws Exception {
    source.start(listener);
    until(source::listening, Duration.ofSeconds(10));
    notifica("{\"a\":1}");
    admin.sql("select pg_notify('outro_canal', 'ignorado')").query().listOfRows();
    notifica("{\"a\":2}");
    until(() -> listener.payloads.size() == 2, Duration.ofSeconds(5));
    assertThat(listener.payloads).containsExactly("{\"a\":1}", "{\"a\":2}");
    assertThat(listener.gaps.get()).as("primeira conexão não é lacuna").isZero();
    assertThat(backends()).as("UMA conexão dedicada, com ApplicationName fixo").isEqualTo(1);
  }

  @Test
  void start_duas_vezes_nao_abre_duas_escutas() throws Exception {
    source.start(listener);
    source.start(listener);
    until(source::listening, Duration.ofSeconds(10));
    assertThat(backends()).isEqualTo(1);
  }

  @Test
  void backend_morto_reconecta_avisa_a_lacuna_e_volta_a_entregar() throws Exception {
    source.start(listener);
    until(source::listening, Duration.ofSeconds(10));
    int mortos =
        admin
            .sql(
                "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name = :a")
            .param("a", app)
            .query(Integer.class)
            .single();
    assertThat(mortos).isEqualTo(1);
    until(() -> listener.gaps.get() == 1 && source.listening(), Duration.ofSeconds(15));
    notifica("{\"depois\":true}");
    until(() -> listener.payloads.contains("{\"depois\":true}"), Duration.ofSeconds(5));
  }

  @Test
  void ouvinte_que_explode_nao_mata_a_escuta() throws Exception {
    source.start(listener);
    until(source::listening, Duration.ofSeconds(10));
    listener.failNext = true;
    notifica("{\"x\":1}");
    notifica("{\"x\":2}");
    until(() -> listener.payloads.contains("{\"x\":2}"), Duration.ofSeconds(5));
  }

  @Test
  void banco_fora_nao_derruba_o_servico_e_tenta_com_backoff() throws Exception {
    AtomicInteger tentativas = new AtomicInteger();
    PostgresEventSource fora =
        new PostgresEventSource(
            () -> {
              tentativas.incrementAndGet();
              throw new SQLException("banco fora");
            },
            props);
    try {
      fora.start(listener); // não pode lançar
      Thread.sleep(2_000);
      assertThat(fora.listening()).isFalse();
      // min 100 ms, teto 400 ms, jitter 50-100 %: 2 s dão entre ~6 e ~14 tentativas (não é laço
      // quente)
      assertThat(tentativas.get()).isBetween(4, 20);
    } finally {
      fora.stop();
    }
  }

  @Test
  void stop_libera_a_conexao_e_e_idempotente() throws Exception {
    source.start(listener);
    until(source::listening, Duration.ofSeconds(10));
    source.stop();
    source.stop();
    until(() -> backends() == 0, Duration.ofSeconds(5));
    assertThat(source.listening()).isFalse();
  }

  @Test
  void stop_sem_start_nao_faz_nada() {
    source.stop();
    assertThat(source.listening()).isFalse();
  }
}
