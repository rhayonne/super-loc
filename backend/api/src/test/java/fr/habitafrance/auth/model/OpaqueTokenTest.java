package fr.habitafrance.auth.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import org.junit.jupiter.api.Test;

class OpaqueTokenTest {

  @Test
  void digest_e_sha256_do_texto_em_utf8_com_32_bytes() throws Exception {
    RefreshToken token = new RefreshToken("abc_DEF-123");
    byte[] esperado =
        MessageDigest.getInstance("SHA-256").digest("abc_DEF-123".getBytes(StandardCharsets.UTF_8));
    assertThat(token.digest().bytes()).hasSize(32).isEqualTo(esperado);
  }

  @Test
  void toString_nunca_vaza_o_segredo() {
    assertThat(new RefreshToken("segredo-super-secreto").toString()).doesNotContain("segredo");
    assertThat(new OneTimeToken("segredo-super-secreto").toString()).doesNotContain("segredo");
    assertThat(new AccessToken("jwt.jwt.jwt").toString()).doesNotContain("jwt");
    assertThat(new ClearPassword("minhaSenha123").toString()).doesNotContain("minhaSenha");
    assertThat(new PasswordHash("$argon2id$v=19$m=19456,t=2,p=1$abc$def").toString())
        .doesNotContain("argon2id");
  }

  @Test
  void recusa_token_vazio() {
    assertThatThrownBy(() -> new RefreshToken(" ")).isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> new OneTimeToken("")).isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void digests_iguais_sao_iguais_por_valor() {
    assertThat(new RefreshToken("x").digest()).isEqualTo(new RefreshToken("x").digest());
    assertThat(new RefreshToken("x").digest()).isNotEqualTo(new RefreshToken("y").digest());
  }
}
