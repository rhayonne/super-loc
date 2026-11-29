package fr.habitafrance.auth.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class PasswordHashTest {

  @Test
  void aceita_argon2id_e_bcrypt_legado() {
    assertThat(new PasswordHash("$argon2id$v=19$m=19456,t=2,p=1$c2Fs$aGFzaA").isArgon2id())
        .isTrue();
    assertThat(
            new PasswordHash("$2a$10$abcdefghijklmnopqrstuuabcdefghijklmnopqrstuvwxyz01234")
                .isLegacyBcrypt())
        .isTrue();
  }

  @Test
  void recusa_senha_em_claro_ou_outro_formato() {
    assertThatThrownBy(() -> new PasswordHash("minhasenha"))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> new PasswordHash("$1$md5$xxxxxxxx"))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void regras_de_politica_da_senha() {
    assertThat(PasswordRules.violations(new ClearPassword("curta"))).containsExactly("length");
    assertThat(PasswordRules.violations(new ClearPassword("a".repeat(129))))
        .containsExactly("length");
    assertThat(PasswordRules.violations(new ClearPassword("oitoCaracteres"))).isEmpty();
  }
}
