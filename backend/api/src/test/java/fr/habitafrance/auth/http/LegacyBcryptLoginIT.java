package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.support.Api;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

/**
 * GATE do hash legado: login real com os hashes bcrypt ($2a$10$) do dump do GoTrue. NÃO roda no
 * `mvn verify` comum (precisa do banco com os dados do dump): é executado por
 * scripts/api/legacy_login_gate.sh, que cria um Postgres DESCARTÁVEL com os usuários do dump e
 * passa em LEGACY_LOGIN_FILE o caminho de um arquivo (chmod 600, apagado depois) com
 * "email<TAB>senha". Imprime só status HTTP e contagens: nunca senha nem hash.
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@EnabledIfEnvironmentVariable(named = "LEGACY_LOGIN_FILE", matches = ".+")
class LegacyBcryptLoginIT {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired MockMvc mvc;

  @Test
  void contas_do_dump_entram_com_o_hash_bcrypt_legado_e_senha_errada_nao() throws Exception {
    Api api = new Api(mvc);
    List<String> linhas = Files.readAllLines(Path.of(System.getenv("LEGACY_LOGIN_FILE")));
    int ok = 0;
    for (String linha : linhas) {
      String[] p = linha.split("\t", 2);
      Api.Resp r = api.login(p[0], p[1]);
      assertThat(r.status()).as("login legado de conta #" + (ok + 1)).isEqualTo(200);
      String at = r.body().path("access_token").asString();
      assertThat(api.get("/auth/v1/user", at).status()).isEqualTo(200);
      assertThat(api.refresh(r.body().path("refresh_token").asString()).status()).isEqualTo(200);
      assertThat(api.login(p[0], p[1] + "x").code()).isEqualTo("invalid_credentials");
      ok++;
    }
    assertThat(ok).isEqualTo(linhas.size()).isGreaterThanOrEqualTo(4);
    Medicao.registra(
        "GATE bcrypt legado: "
            + ok
            + " contas do dump autenticadas (HTTP 200), senha errada recusada");
  }

  private static final class Medicao {
    static void registra(String s) {
      fr.habitafrance.Medicao.registra(s);
    }
  }
}
