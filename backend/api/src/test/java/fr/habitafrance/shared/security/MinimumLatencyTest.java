package fr.habitafrance.shared.security;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class MinimumLatencyTest {
  @Test
  void espera_ate_completar_o_piso_contado_desde_o_inicio() {
    long inicio = System.nanoTime();
    new MinimumLatency(40).await(inicio);
    assertThat((System.nanoTime() - inicio) / 1_000_000).isGreaterThanOrEqualTo(40);
  }

  @Test
  void nao_espera_se_o_piso_ja_foi_ultrapassado_ou_e_zero() {
    long inicio = System.nanoTime() - 100_000_000L;
    long t0 = System.nanoTime();
    new MinimumLatency(40).await(inicio);
    new MinimumLatency(0).await(System.nanoTime());
    assertThat((System.nanoTime() - t0) / 1_000_000).isLessThan(20);
  }
}
