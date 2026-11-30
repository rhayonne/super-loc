package fr.habitafrance.temps_reel.service;

import static fr.habitafrance.temps_reel.service.Fakes.who;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.temps_reel.model.CloseReason;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

@Timeout(30)
class ConnectionRegistryTest {
  private static ConnectionPump pump(UUID user) {
    return new ConnectionPump(
        who(user, UUID.randomUUID(), Instant.now().plusSeconds(60)),
        4,
        Duration.ofSeconds(5),
        Clock.systemUTC());
  }

  @Test
  void limite_por_usuario_responde_429_com_retry_after() {
    ConnectionRegistry reg = new ConnectionRegistry(2, 100);
    UUID u = UUID.randomUUID();
    reg.register(pump(u));
    reg.register(pump(u));
    assertThatThrownBy(() -> reg.register(pump(u)))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.TOO_MANY_STREAMS);
              assertThat(e.status()).isEqualTo(429);
              assertThat(e.retryAfterSeconds()).isPresent();
            });
    reg.register(pump(UUID.randomUUID())); // outro usuario nao e afetado
    assertThat(reg.size()).isEqualTo(3);
  }

  @Test
  void limite_total() {
    ConnectionRegistry reg = new ConnectionRegistry(5, 3);
    for (int i = 0; i < 3; i++) {
      reg.register(pump(UUID.randomUUID()));
    }
    assertThatThrownBy(() -> reg.register(pump(UUID.randomUUID())))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }

  @Test
  void liberar_devolve_a_vaga_e_e_idempotente() {
    ConnectionRegistry reg = new ConnectionRegistry(1, 10);
    UUID u = UUID.randomUUID();
    Lease l = reg.register(pump(u));
    l.close();
    l.close(); // 2a vez nao pode liberar a vaga de outro
    assertThat(reg.size()).isZero();
    reg.register(pump(u));
    assertThatThrownBy(() -> reg.register(pump(u))).isInstanceOf(ApiException.class);
  }

  @Test
  void corrida_nunca_passa_do_limite() throws Exception {
    ConnectionRegistry reg = new ConnectionRegistry(5, 1000);
    UUID u = UUID.randomUUID();
    int tentativas = 200;
    AtomicInteger ok = new AtomicInteger();
    CountDownLatch largada = new CountDownLatch(1);
    try (ExecutorService ex = Executors.newVirtualThreadPerTaskExecutor()) {
      List<Future<?>> fs = new ArrayList<>();
      for (int i = 0; i < tentativas; i++) {
        fs.add(
            ex.submit(
                () -> {
                  largada.await();
                  try {
                    reg.register(pump(u));
                    ok.incrementAndGet();
                  } catch (ApiException e) {
                    // esperado para o excedente
                  }
                  return null;
                }));
      }
      largada.countDown();
      for (Future<?> f : fs) {
        f.get();
      }
    }
    assertThat(ok.get()).isEqualTo(5);
    assertThat(reg.size()).isEqualTo(5);
  }

  @Test
  void snapshot_e_fechamento_geral() {
    ConnectionRegistry reg = new ConnectionRegistry(5, 10);
    ConnectionPump a = pump(UUID.randomUUID());
    ConnectionPump b = pump(UUID.randomUUID());
    reg.register(a);
    reg.register(b);
    List<ConnectionPump> snap = reg.snapshot();
    assertThat(snap).containsExactlyInAnyOrder(a, b);
    snap.clear(); // mexer na copia nao mexe no registro
    assertThat(reg.size()).isEqualTo(2);
    reg.closeAll(CloseReason.SERVER_SHUTDOWN);
    assertThat(a.closing()).contains(CloseReason.SERVER_SHUTDOWN);
    assertThat(b.closing()).contains(CloseReason.SERVER_SHUTDOWN);
  }
}
