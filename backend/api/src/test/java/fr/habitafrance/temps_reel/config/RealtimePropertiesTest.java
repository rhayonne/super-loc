package fr.habitafrance.temps_reel.config;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class RealtimePropertiesTest {
  @Test
  void valores_padrao_do_yml_sao_validos() {
    RealtimeProperties p = new RealtimeProperties(5, 1000, 20, 64, 1000, 30, 500, 30000, 30);
    assertThat(p.maxPerUser()).isEqualTo(5);
    assertThat(new RealtimeProperties(1, 1, 1, 2, 0, 1, 1, 1, 1).replayBuffer()).isZero();
  }

  @Test
  void limite_absurdo_derruba_a_subida() {
    int[][] ruins = {
      {0, 1000, 20, 64, 1000, 30, 500, 30000, 30},
      {5, 0, 20, 64, 1000, 30, 500, 30000, 30},
      {5, 1000, 0, 64, 1000, 30, 500, 30000, 30},
      {5, 1000, 20, 1, 1000, 30, 500, 30000, 30},
      {5, 1000, 20, 64, -1, 30, 500, 30000, 30},
      {5, 1000, 20, 64, 1000, 0, 500, 30000, 30},
      {5, 1000, 20, 64, 1000, 30, 0, 30000, 30},
      {5, 1000, 20, 64, 1000, 30, 500, 100, 30},
      {5, 1000, 20, 64, 1000, 30, 500, 30000, 0},
    };
    for (int[] r : ruins) {
      assertThatThrownBy(
              () -> new RealtimeProperties(r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8]))
          .isInstanceOf(IllegalArgumentException.class);
    }
  }
}
