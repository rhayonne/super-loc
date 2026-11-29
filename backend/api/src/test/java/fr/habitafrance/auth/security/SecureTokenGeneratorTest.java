package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Base64;
import java.util.HashSet;
import java.util.Set;
import org.junit.jupiter.api.Test;

class SecureTokenGeneratorTest {
  private final SecureTokenGenerator gerador = new SecureTokenGenerator();

  @Test
  void refresh_token_e_32_bytes_em_base64url_sem_padding() {
    String v = gerador.newRefreshToken().value();
    assertThat(v).hasSize(43).matches("[A-Za-z0-9_-]+");
    assertThat(Base64.getUrlDecoder().decode(v)).hasSize(32);
  }

  @Test
  void token_de_uso_unico_tem_a_mesma_forma() {
    assertThat(gerador.newOneTimeToken().value()).hasSize(43).matches("[A-Za-z0-9_-]+");
  }

  @Test
  void nao_repete() {
    Set<String> vistos = new HashSet<>();
    for (int i = 0; i < 1000; i++) {
      assertThat(vistos.add(gerador.newRefreshToken().value())).isTrue();
    }
  }

  @Test
  void senha_aleatoria_do_convite_e_longa_e_valida() {
    assertThat(gerador.randomPassword().value().length()).isBetween(8, 128);
  }
}
