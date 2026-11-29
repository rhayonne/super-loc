package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

class HashingGateTest {

  @Test
  void executa_e_devolve_o_resultado() {
    assertThat(new HashingGate(2, 100).run(() -> "ok")).isEqualTo("ok");
  }

  @Test
  void recusa_com_429_quando_todas_as_vagas_estao_ocupadas() throws Exception {
    HashingGate gate = new HashingGate(1, 20);
    CountDownLatch dentro = new CountDownLatch(1);
    CountDownLatch solta = new CountDownLatch(1);
    Thread ocupante =
        Thread.ofPlatform()
            .start(
                () ->
                    gate.run(
                        () -> {
                          dentro.countDown();
                          try {
                            solta.await(5, TimeUnit.SECONDS);
                          } catch (InterruptedException e) {
                            Thread.currentThread().interrupt();
                          }
                          return null;
                        }));
    assertThat(dentro.await(5, TimeUnit.SECONDS)).isTrue();
    assertThatThrownBy(() -> gate.run(() -> "nunca"))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.OVER_REQUEST_RATE_LIMIT));
    solta.countDown();
    ocupante.join(5000);
    assertThat(gate.run(() -> "livre de novo")).isEqualTo("livre de novo");
  }

  @Test
  void libera_a_vaga_mesmo_quando_a_tarefa_lanca() {
    HashingGate gate = new HashingGate(1, 20);
    assertThatThrownBy(
            () ->
                gate.run(
                    () -> {
                      throw new IllegalStateException("x");
                    }))
        .isInstanceOf(IllegalStateException.class);
    assertThat(gate.run(() -> 1)).isEqualTo(1);
  }

  @Test
  void thread_interrompida_recebe_429_e_mantem_o_sinal_de_interrupcao() {
    HashingGate gate = new HashingGate(1, 1000);
    Thread.currentThread().interrupt();
    try {
      assertThatThrownBy(() -> gate.run(() -> "x"))
          .isInstanceOfSatisfying(
              ApiException.class,
              e -> assertThat(e.code()).isEqualTo(ErrorCode.OVER_REQUEST_RATE_LIMIT));
      assertThat(Thread.currentThread().isInterrupted()).isTrue();
    } finally {
      Thread.interrupted(); // limpa o sinal para não contaminar outros testes
    }
  }
}
