package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.shared.error.ApiException;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

/**
 * Atraso progressivo por (IP + conta): desacelera o atacante SEM travar a conta do dono (que entra
 * de outro IP). Relógio manual: nada de sleep.
 */
class ProgressiveLoginDelayTest {
  private static final class Relogio extends java.time.Clock {
    Instant agora = Instant.parse("2026-11-30T12:00:00Z");

    @Override
    public java.time.ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public java.time.Clock withZone(java.time.ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return agora;
    }

    void avanca(Duration d) {
      agora = agora.plus(d);
    }
  }

  private final Relogio relogio = new Relogio();
  private final ProgressiveLoginDelay delay = new ProgressiveLoginDelay(relogio, 1, 300, 1000);

  private long espera(String ip, String conta) {
    try {
      delay.require(ip, conta);
      return 0;
    } catch (ApiException e) {
      assertThat(e.status()).isEqualTo(429);
      return e.retryAfterSeconds().orElseThrow();
    }
  }

  @Test
  void sem_falhas_nao_ha_espera() {
    assertThatCode(() -> delay.require("203.0.113.1", "a@example.fr")).doesNotThrowAnyException();
  }

  @Test
  void falhas_dobram_a_espera_1_2_4_8_e_param_no_teto() {
    String ip = "203.0.113.1";
    String conta = "a@example.fr";
    long[] esperado = {1, 2, 4, 8, 16, 32, 64, 128, 256, 300, 300};
    for (long e : esperado) {
      delay.failure(ip, conta);
      assertThat(espera(ip, conta)).isEqualTo(e);
      relogio.avanca(Duration.ofSeconds(e)); // espera o fim da janela para tentar de novo
      assertThat(espera(ip, conta)).isZero();
    }
  }

  @Test
  void durante_a_janela_a_tentativa_e_recusada_com_retry_after_e_depois_passa() {
    delay.failure("203.0.113.1", "a@example.fr");
    delay.failure("203.0.113.1", "a@example.fr"); // 2 s
    assertThat(espera("203.0.113.1", "a@example.fr")).isEqualTo(2);
    relogio.avanca(Duration.ofMillis(1500));
    assertThat(espera("203.0.113.1", "a@example.fr")).isEqualTo(1); // arredonda para cima
    relogio.avanca(Duration.ofMillis(600));
    assertThat(espera("203.0.113.1", "a@example.fr")).isZero();
  }

  @Test
  void o_atacante_nao_atrasa_o_dono_de_outro_ip_nem_outra_conta_do_mesmo_ip() {
    for (int i = 0; i < 12; i++) {
      delay.failure("198.51.100.66", "vitima@example.fr");
    }
    assertThat(espera("198.51.100.66", "vitima@example.fr")).isPositive();
    assertThat(espera("203.0.113.5", "vitima@example.fr")).as("dono, outro IP").isZero();
    assertThat(espera("198.51.100.66", "outra@example.fr")).as("outra conta").isZero();
  }

  @Test
  void conta_sem_distincao_de_caixa_e_ip_nulo_conta_como_desconhecido() {
    delay.failure(null, "A@Example.fr ");
    assertThat(espera(null, "a@example.fr")).isEqualTo(1);
    assertThat(espera("203.0.113.9", "a@example.fr")).isZero();
  }

  @Test
  void sucesso_zera_o_contador_e_o_esquecimento_acontece_apos_uma_hora_sem_falhas() {
    delay.failure("203.0.113.1", "a@example.fr");
    delay.failure("203.0.113.1", "a@example.fr");
    delay.success("203.0.113.1", "a@example.fr");
    assertThat(espera("203.0.113.1", "a@example.fr")).isZero();

    for (int i = 0; i < 6; i++) {
      delay.failure("203.0.113.1", "b@example.fr");
    }
    relogio.avanca(Duration.ofHours(2));
    delay.failure(
        "203.0.113.1", "b@example.fr"); // recomeça do 1 s (a história antiga foi esquecida)
    assertThat(espera("203.0.113.1", "b@example.fr")).isEqualTo(1);
  }

  @Test
  void memoria_limitada_ao_atingir_o_teto_descarta_expirados_e_deixa_passar_o_excedente() {
    ProgressiveLoginDelay pequeno = new ProgressiveLoginDelay(relogio, 1, 300, 2);
    pequeno.failure("203.0.113.1", "a@example.fr");
    pequeno.failure("203.0.113.1", "b@example.fr");
    pequeno.failure("203.0.113.1", "c@example.fr"); // cheio de ativos: não registra (fail-open)
    assertThatThrownBy(() -> pequeno.require("203.0.113.1", "a@example.fr"))
        .isInstanceOf(ApiException.class);
    assertThatCode(() -> pequeno.require("203.0.113.1", "c@example.fr")).doesNotThrowAnyException();
    // passada a janela e o prazo de esquecimento, os antigos saem e o novo cabe
    relogio.avanca(Duration.ofHours(2));
    pequeno.failure("203.0.113.1", "c@example.fr");
    assertThatThrownBy(() -> pequeno.require("203.0.113.1", "c@example.fr"))
        .isInstanceOf(ApiException.class);
  }
}
