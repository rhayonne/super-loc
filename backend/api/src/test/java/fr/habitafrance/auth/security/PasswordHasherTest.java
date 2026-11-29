package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

class PasswordHasherTest {

  /** Parâmetros de PRODUÇÃO (m=19 MiB, t=4, p=1 (medido ~31 ms). */
  private static ArgonBcryptPasswordHasher hasher;

  @BeforeAll
  static void cria() {
    hasher = new ArgonBcryptPasswordHasher(new AuthProperties.Password(19456, 4, 1, 2, 2000));
  }

  @Test
  void gera_argon2id_em_formato_phc_com_os_parametros_do_contrato() {
    PasswordHash hash = hasher.hash(new ClearPassword("senhaSegura123"));
    assertThat(hash.value()).startsWith("$argon2id$v=19$m=19456,t=4,p=1$");
    assertThat(hash.isArgon2id()).isTrue();
  }

  @Test
  void dois_hashes_da_mesma_senha_diferem_pelo_sal() {
    ClearPassword senha = new ClearPassword("senhaSegura123");
    assertThat(hasher.hash(senha)).isNotEqualTo(hasher.hash(senha));
  }

  @Test
  void verifica_senha_certa_e_errada() {
    PasswordHash hash = hasher.hash(new ClearPassword("senhaSegura123"));
    assertThat(hasher.matches(new ClearPassword("senhaSegura123"), hash)).isTrue();
    assertThat(hasher.matches(new ClearPassword("senhaSegura124"), hash)).isFalse();
  }

  @Test
  void verifica_hash_bcrypt_legado_do_dump() {
    String legado = new BCryptPasswordEncoder(10).encode("antigaSenha99");
    assertThat(legado).startsWith("$2a$10$");
    PasswordHash hash = new PasswordHash(legado);
    assertThat(hasher.matches(new ClearPassword("antigaSenha99"), hash)).isTrue();
    assertThat(hasher.matches(new ClearPassword("outra"), hash)).isFalse();
  }

  @Test
  void hash_corrompido_nunca_lanca_apenas_recusa() {
    assertThat(hasher.matches(new ClearPassword("x"), new PasswordHash("$argon2id$lixo")))
        .isFalse();
    assertThat(hasher.matches(new ClearPassword("x"), new PasswordHash("$2a$10$curto"))).isFalse();
  }

  @Test
  void queima_tempo_equivalente_sem_lancar() {
    hasher.burn(new ClearPassword("qualquer"));
  }

  /**
   * Medição pedida (tempo de hash por número de iterações). Não é limite de falha: vai ao
   * relatório.
   */
  @org.junit.jupiter.params.ParameterizedTest
  @org.junit.jupiter.params.provider.ValueSource(ints = {2, 3, 4})
  void mede_o_tempo_de_hash_com_m_19456(int t) {
    ArgonBcryptPasswordHasher h =
        new ArgonBcryptPasswordHasher(new AuthProperties.Password(19456, t, 1, 2, 2000));
    ClearPassword senha = new ClearPassword("senhaSegura123");
    h.hash(senha); // aquecimento (JIT)
    int n = 30;
    long inicio = System.nanoTime();
    PasswordHash ph = null;
    for (int i = 0; i < n; i++) {
      ph = h.hash(senha);
    }
    double hashMs = (System.nanoTime() - inicio) / 1e6 / n;
    inicio = System.nanoTime();
    for (int i = 0; i < n; i++) {
      h.matches(senha, ph);
    }
    double verMs = (System.nanoTime() - inicio) / 1e6 / n;
    fr.habitafrance.Medicao.registra(
        String.format(
            "ARGON2ID m=19456 t=%d p=1: hash=%.1f ms verify=%.1f ms (n=%d)", t, hashMs, verMs, n));
    assertThat(hashMs).isBetween(1.0, 2000.0);
  }

  @Test
  void estrategia_que_lanca_vira_recusa_e_nao_500() {
    AuthProperties.Password p = new AuthProperties.Password(1024, 1, 1, 2, 1000);
    HashScheme quebrada =
        new HashScheme() {
          @Override
          public boolean supports(PasswordHash hash) {
            return true;
          }

          @Override
          public boolean matches(ClearPassword password, PasswordHash hash) {
            throw new IllegalStateException("boom");
          }
        };
    ArgonBcryptPasswordHasher h =
        new ArgonBcryptPasswordHasher(
            new Argon2Scheme(p), java.util.List.of(quebrada), new HashingGate(2, 1000));
    assertThat(h.matches(new ClearPassword("x"), HASH_QUALQUER)).isFalse();
  }

  private static final PasswordHash HASH_QUALQUER =
      new PasswordHash("$argon2id$v=19$m=1024,t=1,p=1$c2Fs$aGFzaA");
}
