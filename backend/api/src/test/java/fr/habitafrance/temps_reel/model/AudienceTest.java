package fr.habitafrance.temps_reel.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class AudienceTest {
  private final UUID a = UUID.randomUUID();
  private final UUID b = UUID.randomUUID();

  @Test
  void contem_so_os_destinatarios() {
    Audience audience = Audience.of(a);
    assertThat(audience.contains(a)).isTrue();
    assertThat(audience.contains(b)).isFalse();
    assertThat(audience.contains(null)).isFalse();
  }

  @Test
  void imutavel_e_sem_duplicatas() {
    Set<UUID> origem = new HashSet<>(List.of(a));
    Audience audience = Audience.of(origem);
    origem.add(b);
    assertThat(audience.contains(b)).as("a audiencia nao enxerga mudancas na origem").isFalse();
    assertThat(Audience.of(a, a, b).size()).isEqualTo(2);
    assertThatThrownBy(() -> audience.members().add(b))
        .isInstanceOf(UnsupportedOperationException.class);
  }

  @Test
  void vazia_e_reconhecida() {
    assertThat(Audience.of().isEmpty()).isTrue();
    assertThat(Audience.of(a).isEmpty()).isFalse();
  }

  @Test
  void toString_nao_revela_identificadores() {
    assertThat(Audience.of(a, b).toString()).doesNotContain(a.toString()).contains("2");
  }
}
