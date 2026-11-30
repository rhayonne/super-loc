package fr.habitafrance.temps_reel.config;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.repository.EventSource;
import fr.habitafrance.temps_reel.repository.SourceListener;
import fr.habitafrance.temps_reel.service.ConnectionPump;
import fr.habitafrance.temps_reel.service.ConnectionRegistry;
import fr.habitafrance.temps_reel.service.SessionWatchdog;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

class RealtimeLifecycleTest {
  private final RealtimeProperties props =
      new RealtimeProperties(5, 100, 20, 8, 10, 1, 100, 400, 30);

  private static final class FakeSource implements EventSource {
    SourceListener started;
    boolean stopped;

    @Override
    public void start(SourceListener listener) {
      started = listener;
    }

    @Override
    public void stop() {
      stopped = true;
    }

    @Override
    public boolean listening() {
      return started != null && !stopped;
    }
  }

  @Test
  void sobe_a_escuta_agenda_a_revalidacao_e_na_parada_fecha_os_streams_primeiro() throws Exception {
    FakeSource source = new FakeSource();
    ConnectionRegistry registry = new ConnectionRegistry(5, 100);
    ConnectionPump pump =
        new ConnectionPump(
            new AuthenticatedPrincipal(
                UUID.randomUUID(), UUID.randomUUID(), Instant.now().plusSeconds(60)),
            4,
            Duration.ofSeconds(5),
            Clock.systemUTC());
    registry.register(pump);
    AtomicInteger sweeps = new AtomicInteger();
    SessionWatchdog dog =
        new SessionWatchdog(
            registry,
            refs -> {
              sweeps.incrementAndGet();
              return java.util.Set.of();
            },
            10);
    SourceListener listener =
        new SourceListener() {
          @Override
          public void onPayload(String payload) {}

          @Override
          public void onGap() {}
        };
    RealtimeLifecycle life = new RealtimeLifecycle(source, listener, registry, dog, props);

    assertThat(life.isRunning()).isFalse();
    life.start();
    assertThat(life.isRunning()).isTrue();
    assertThat(source.started).isSameAs(listener);
    long limit = System.nanoTime() + Duration.ofSeconds(5).toNanos();
    while (sweeps.get() == 0 && System.nanoTime() < limit) {
      Thread.sleep(20);
    }
    assertThat(sweeps.get()).as("a revalidação roda sozinha").isGreaterThanOrEqualTo(1);
    // a conexão aberta caiu na revalidação (a sessão fictícia não vale): o motivo é o do vigia
    assertThat(pump.closing()).contains(CloseReason.SESSION_ENDED);

    life.stop();
    assertThat(life.isRunning()).isFalse();
    assertThat(source.stopped).isTrue();
    assertThat(life.getPhase())
        .as("para ANTES do encerramento gracioso do Tomcat")
        .isEqualTo(Integer.MAX_VALUE);
  }

  @Test
  void parar_sem_ter_iniciado_nao_quebra() {
    RealtimeLifecycle life =
        new RealtimeLifecycle(
            new FakeSource(),
            new SourceListener() {
              @Override
              public void onPayload(String payload) {}

              @Override
              public void onGap() {}
            },
            new ConnectionRegistry(1, 1),
            new SessionWatchdog(new ConnectionRegistry(1, 1), refs -> java.util.Set.of(), 1),
            props);
    life.stop();
    assertThat(life.isRunning()).isFalse();
  }
}
