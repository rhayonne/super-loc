package fr.habitafrance.auth.config;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Duration;
import org.junit.jupiter.api.Test;

/** E4d: a janela da purga nunca pode ficar abaixo de 1 dia (o link de ativação vale 24 h). */
class PurgePropertiesTest {
  @Test
  void padrao_sao_7_dias_e_lote_de_500() {
    PurgeProperties p = new PurgeProperties(7, 500);
    assertThat(p.olderThan()).isEqualTo(Duration.ofDays(7));
    assertThat(p.batchSize()).isEqualTo(500);
  }

  @Test
  void janela_menor_que_1_dia_derruba_a_subida() {
    assertThatThrownBy(() -> new PurgeProperties(0, 500))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> new PurgeProperties(-3, 500))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void lote_fora_de_1_a_1000_derruba_a_subida() {
    assertThatThrownBy(() -> new PurgeProperties(7, 0))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> new PurgeProperties(7, 1001))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(new PurgeProperties(1, 1).batchSize()).isEqualTo(1);
    assertThat(new PurgeProperties(1, 1000).batchSize()).isEqualTo(1000);
  }
}
