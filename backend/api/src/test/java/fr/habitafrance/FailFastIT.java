package fr.habitafrance;

import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;

/**
 * Segredo JWT fraco/ausente TEM de impedir a partida, inclusive com {@code
 * lazy-initialization=true} (usada na configuração enxuta de memória): fail-fast, nunca descobrir
 * no primeiro login.
 */
class FailFastIT {

  private void sobe(String segredo) {
    new SpringApplicationBuilder(ApiApplication.class)
        .web(WebApplicationType.NONE)
        .run(
            "--spring.main.lazy-initialization=true",
            "--api.auth.jwt-secret=" + segredo,
            "--spring.datasource.url=jdbc:postgresql://localhost:1/x")
        .close();
  }

  @Test
  void segredo_curto_impede_a_partida_mesmo_com_inicializacao_preguicosa() {
    assertThatThrownBy(() -> sobe("curto")).hasStackTraceContaining("AUTH_JWT_SECRET");
  }

  @Test
  void segredo_ausente_impede_a_partida() {
    assertThatThrownBy(() -> sobe("")).hasStackTraceContaining("AUTH_JWT_SECRET");
  }
}
