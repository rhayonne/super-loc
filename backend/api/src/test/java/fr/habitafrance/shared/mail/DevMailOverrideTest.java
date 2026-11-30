package fr.habitafrance.shared.mail;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.model.Email;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

/**
 * mailTo só é honrado se IGUAL a DEV_TEST_EMAIL: senão o link/e-mail iria a um endereço do
 * atacante.
 */
class DevMailOverrideTest {
  private static DevMailOverride com(String dev) {
    return new DevMailOverride(new AppProperties("http://x", List.of(), dev, false, null));
  }

  private final Email real = Email.of("vrai@example.fr");

  @Test
  void igual_ao_endereco_de_teste_e_honrado_sem_caixa_e_com_espacos() {
    assertThat(com("Test@Dev.fr").resolve(real, Optional.of("  test@dev.FR ")))
        .isEqualTo(Email.of("test@dev.fr"));
  }

  @Test
  void qualquer_outro_endereco_e_ignorado() {
    assertThat(com("test@dev.fr").resolve(real, Optional.of("atacante@evil.fr"))).isEqualTo(real);
    assertThat(com("test@dev.fr").honored(Optional.of("test@dev.fr.evil.fr"))).isEmpty();
    assertThat(com("test@dev.fr").resolve(real, Optional.empty())).isEqualTo(real);
  }

  @Test
  void sem_dev_test_email_configurado_nunca_honra() {
    assertThat(com(null).resolve(real, Optional.of("atacante@evil.fr"))).isEqualTo(real);
    assertThat(com("  ").resolve(real, Optional.of("  "))).isEqualTo(real);
    assertThat(com("").honored(Optional.of(""))).isEmpty();
  }

  @Test
  void endereco_de_teste_configurado_invalido_nao_derruba() {
    assertThat(com("sem-arroba").honored(Optional.of("sem-arroba"))).isEmpty();
  }
}
