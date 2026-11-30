package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.atLeast;
import static org.mockito.Mockito.verify;

import fr.habitafrance.auth.service.AccountFailureCap;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * E4c / decisão 3 (ADVERSO): teto por conta contra ataque DISTRIBUÍDO. Teto reduzido a 4 falhas / 2
 * IPs para o teste (padrão de produção: 20 / 3 / 24 h).
 */
@SpringBootTest(
    properties = {
      "api.auth.protection.failure-cap=4",
      "api.auth.protection.min-distinct-ips=2",
      "api.auth.protection.failure-window-seconds=3600"
    })
@AutoConfigureMockMvc
@ActiveProfiles("test")
@org.junit.jupiter.api.extension.ExtendWith(
    org.springframework.boot.test.system.OutputCaptureExtension.class)
class TetoPorContaIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired RateLimiter limiter;
  @Autowired AccountFailureCap cap;

  @BeforeEach
  void zera() {
    limiter.reset();
    cap.reset();
  }

  private Api.Resp falhaDe(String ip, String email) throws Exception {
    return api()
        .postFromIp(
            "/auth/v1/token?grant_type=password",
            Map.of("email", email, "password", "senhaErrada-" + ip),
            ip);
  }

  private Api.Resp loginDe(String ip, String email, String senha) throws Exception {
    return api()
        .postFromIp(
            "/auth/v1/token?grant_type=password", Map.of("email", email, "password", senha), ip);
  }

  /**
   * Espera (o envio é em segundo plano) pelo e-mail de desbloqueio ao destinatário; null se não
   * vier.
   */
  private MailMessage esperaDesbloqueio(String para, long ms) throws Exception {
    long fim = System.currentTimeMillis() + ms;
    while (System.currentTimeMillis() < fim) {
      ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
      verify(mail, atLeast(0)).send(cap.capture());
      List<MailMessage> todos = cap.getAllValues();
      for (int i = todos.size() - 1; i >= 0; i--) {
        MailMessage m = todos.get(i);
        if (m.to().value().equals(para) && m.text().contains("k=login_unlock")) {
          return m;
        }
      }
      Thread.sleep(50);
    }
    return null;
  }

  private static String semInstance(Api.Resp r) {
    return r.raw().replaceAll("\"instance\":\"[^\"]*\"", "");
  }

  private void ataqueDistribuido(String email) throws Exception {
    for (int i = 1; i <= 4; i++) {
      assertThat(falhaDe("198.51.100." + i, email).code()).isEqualTo("invalid_credentials");
    }
  }

  @Test
  void ataque_distribuido_dispara_o_desafio_e_o_dono_recupera_com_o_link_do_email(
      org.springframework.boot.test.system.CapturedOutput saida) throws Exception {
    String dono = email();
    cadastra(dono);
    ataqueDistribuido(dono);

    // mesmo com a senha CERTA (e vinda de um IP novo) a conta recusa, e continua recusando
    Api.Resp certa = loginDe("203.0.113.50", dono, SENHA);
    assertThat(certa.status()).isEqualTo(403);
    assertThat(certa.code()).isEqualTo("login_verification_required");
    assertThat(loginDe("203.0.113.51", dono, SENHA).code())
        .as("a senha certa não desfaz o desafio")
        .isEqualTo("login_verification_required");

    // o dono recebe o link na caixa REAL; uso único
    MailMessage m = esperaDesbloqueio(dono, 3000);
    assertThat(m).as("e-mail de desbloqueio").isNotNull();
    assertThat(m.text()).doesNotContain("198.51.100", "203.0.113");
    String[] t = ottDoTexto(m);
    assertThat(t[1]).isEqualTo("login_unlock");
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("kind").asString()).isEqualTo("login_unlock");
    assertThat(red.body().path("password_setup_required").asBoolean()).isFalse();
    // o link já abre uma sessão NORMAL (o atacante, que continua batendo, não pode re-bloquear o
    // dono)
    assertThat(api().get("/auth/v1/user", red.body().path("access_token").asString()).status())
        .isEqualTo(200);
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).code())
        .as("uso único")
        .isEqualTo("otp_expired");

    // e o login com senha volta
    assertThat(loginDe("203.0.113.52", dono, SENHA).status()).isEqualTo(200);

    // nada sensível no log: nem o link (ott), nem a senha, nem o e-mail, nem os IPs do ataque
    String log = saida.getAll();
    for (String segredo : List.of(t[0], SENHA, "senhaErrada-", dono, "198.51.100.", "203.0.113.")) {
      assertThat(log)
          .as("log vazou: " + segredo.substring(0, Math.min(6, segredo.length())))
          .doesNotContain(segredo);
    }
  }

  /**
   * O dono que perdeu o 1º e-mail pede outro tentando entrar; o link anterior morre (um ativo por
   * vez).
   */
  @Test
  void conta_em_desafio_reenvia_o_link_no_maximo_1_por_hora_e_o_anterior_morre() throws Exception {
    String dono = email();
    cadastra(dono);
    ataqueDistribuido(dono);
    MailMessage primeiro = esperaDesbloqueio(dono, 3000);
    assertThat(primeiro).isNotNull();
    String[] t1 = ottDoTexto(primeiro);

    // 2ª tentativa em desafio na mesma hora: o limite de 1/h por endereço barra o reenvio (nenhum
    // e-mail novo)
    assertThat(loginDe("203.0.113.90", dono, SENHA).code())
        .isEqualTo("login_verification_required");
    Thread.sleep(400);
    assertThat(ottDoTexto(esperaDesbloqueio(dono, 500))[0]).isEqualTo(t1[0]);

    // passada a hora (limitador zerado), a tentativa seguinte pede um NOVO link e o anterior morre
    limiter.reset();
    assertThat(loginDe("203.0.113.91", dono, SENHA).code())
        .isEqualTo("login_verification_required");
    String[] t2 = null;
    for (int i = 0; i < 60 && t2 == null; i++) {
      String[] t = ottDoTexto(esperaDesbloqueio(dono, 500));
      if (!t[0].equals(t1[0])) {
        t2 = t;
      } else {
        Thread.sleep(50);
      }
    }
    assertThat(t2).as("novo link enviado").isNotNull();
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t1[0], "kind", "login_unlock")).code())
        .as("o link anterior foi substituído")
        .isEqualTo("otp_expired");
    assertThat(
            api().post("/auth/v1/redeem", Map.of("token", t2[0], "kind", "login_unlock")).status())
        .isEqualTo(200);
    assertThat(loginDe("203.0.113.92", dono, SENHA).status()).isEqualTo(200);
  }

  @Test
  void atacante_nao_ganha_oraculo_conta_inexistente_responde_igual_e_nao_recebe_email()
      throws Exception {
    String dono = email();
    cadastra(dono);
    String fantasma = email();
    ataqueDistribuido(dono);
    ataqueDistribuido(fantasma);

    Api.Resp a = loginDe("203.0.113.60", dono, SENHA);
    Api.Resp b = loginDe("203.0.113.60", fantasma, SENHA);
    assertThat(a.status()).isEqualTo(403);
    assertThat(semInstance(a))
        .as("corpo idêntico, exista a conta ou não")
        .isEqualTo(semInstance(b));
    assertThat(a.header("x-supabase-api-version")).isEqualTo(b.header("x-supabase-api-version"));

    assertThat(esperaDesbloqueio(dono, 3000)).isNotNull();
    assertThat(esperaDesbloqueio(fantasma, 500)).as("nada vai a um endereço inexistente").isNull();
  }

  @Test
  void um_ip_so_nunca_dispara_o_desafio_o_dono_errando_muito_continua_entrando() throws Exception {
    String dono = email();
    cadastra(dono);
    for (int i = 0; i < 12; i++) {
      assertThat(loginDe("198.51.100.99", dono, "errada-" + i).code())
          .isEqualTo("invalid_credentials");
      loginDelay.reset(); // o atraso progressivo (outro mecanismo) atrasaria a próxima do mesmo IP
    }
    assertThat(loginDe("198.51.100.99", dono, SENHA).status()).isEqualTo(200);
    assertThat(cap.isChallenged(dono)).isFalse();
  }

  @Test
  void recuperar_a_senha_por_e_mail_tambem_desfaz_o_desafio() throws Exception {
    String dono = email();
    cadastra(dono);
    ataqueDistribuido(dono);
    assertThat(loginDe("203.0.113.70", dono, SENHA).code())
        .isEqualTo("login_verification_required");

    api().post("/auth/v1/recover", Map.of("email", dono));
    ArgumentCaptor<MailMessage> capt = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail, atLeast(1)).send(capt.capture());
    MailMessage rec =
        capt.getAllValues().reversed().stream()
            .filter(m -> m.to().value().equals(dono) && m.text().contains("k=recovery"))
            .findFirst()
            .orElseThrow();
    String[] t = ottDoTexto(rec);
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).status())
        .isEqualTo(200);
    assertThat(loginDe("203.0.113.71", dono, SENHA).status()).isEqualTo(200);
  }

  @Test
  void depois_de_desfeito_o_atacante_precisa_de_novas_falhas_e_o_dono_recebe_novo_link()
      throws Exception {
    String dono = email();
    cadastra(dono);
    ataqueDistribuido(dono);
    assertThat(esperaDesbloqueio(dono, 3000)).isNotNull();
    cap.clear(dono); // o que o link faz
    assertThat(loginDe("203.0.113.80", dono, SENHA).status()).isEqualTo(200);
    assertThat(cap.isChallenged(dono)).isFalse();
    verify(mail, atLeast(1)).send(any());
  }
}
