package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.options;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * T11 (rate limit, enumeração), T14 (tempo), CORS estrito, cabeçalhos, tamanho e logs sem segredos.
 */
@SpringBootTest(
    properties = {
      "api.rate-limit.auth-per5min=4",
      "api.rate-limit.refresh-per5min=2",
      "api.rate-limit.redeem-per5min=2",
      "api.allowed-origins=http://localhost:44785"
    })
@AutoConfigureMockMvc
@ActiveProfiles("test")
@ExtendWith(OutputCaptureExtension.class)
class HardeningIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired RateLimiter limiter;

  @BeforeEach
  void zera() {
    limiter.reset();
  }

  // ---------- T11: limite por IP
  @Test
  void o_5o_login_do_mesmo_ip_em_5_min_recebe_429_com_retry_after_e_outro_ip_nao()
      throws Exception {
    for (int i = 0; i < 4; i++) {
      assertThat(
              api()
                  .postFromIp(
                      "/auth/v1/token?grant_type=password",
                      Map.of("email", email(), "password", SENHA),
                      "198.51.100.1")
                  .status())
          .isEqualTo(400);
    }
    Api.Resp r =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", email(), "password", SENHA),
                "198.51.100.1");
    assertThat(r.status()).isEqualTo(429);
    assertThat(r.code()).isEqualTo("over_request_rate_limit");
    assertThat(Long.parseLong(r.header("Retry-After"))).isBetween(1L, 300L);
    assertThat(r.header("x-supabase-api-version")).isEqualTo("2024-01-01");
    assertThat(
            api()
                .postFromIp(
                    "/auth/v1/token?grant_type=password",
                    Map.of("email", email(), "password", SENHA),
                    "198.51.100.2")
                .status())
        .isEqualTo(400);
  }

  @Test
  void signup_divide_o_balde_do_login_e_refresh_e_redeem_tem_o_seu() throws Exception {
    for (int i = 0; i < 4; i++) {
      api()
          .postFromIp(
              "/auth/v1/signup", Map.of("email", "nao-e-email", "password", SENHA), "198.51.100.5");
    }
    assertThat(
            api()
                .postFromIp(
                    "/auth/v1/token?grant_type=password",
                    Map.of("email", email(), "password", SENHA),
                    "198.51.100.5")
                .status())
        .isEqualTo(429);
    for (int i = 0; i < 2; i++) {
      assertThat(
              api()
                  .postFromIp(
                      "/auth/v1/token?grant_type=refresh_token",
                      Map.of("refresh_token", "x"),
                      "198.51.100.6")
                  .status())
          .isEqualTo(400);
    }
    assertThat(
            api()
                .postFromIp(
                    "/auth/v1/token?grant_type=refresh_token",
                    Map.of("refresh_token", "x"),
                    "198.51.100.6")
                .status())
        .isEqualTo(429);
    for (int i = 0; i < 2; i++) {
      assertThat(api().postFromIp("/auth/v1/redeem", Map.of("token", "x"), "198.51.100.7").status())
          .isEqualTo(400);
    }
    assertThat(api().postFromIp("/auth/v1/redeem", Map.of("token", "x"), "198.51.100.7").status())
        .isEqualTo(429);
  }

  @Test
  void recover_limita_por_email_1_por_60s_valendo_para_existente_ou_nao() throws Exception {
    String existente = email();
    cadastra(existente);
    String fantasma = email();
    assertThat(api().post("/auth/v1/recover", Map.of("email", existente)).status()).isEqualTo(200);
    assertThat(api().post("/auth/v1/recover", Map.of("email", fantasma)).status()).isEqualTo(200);
    Api.Resp a = api().post("/auth/v1/recover", Map.of("email", existente));
    Api.Resp b = api().post("/auth/v1/recover", Map.of("email", fantasma));
    assertThat(a.status()).isEqualTo(429);
    assertThat(b.status()).isEqualTo(429);
    assertThat(a.raw()).isEqualTo(b.raw());
    assertThat(a.code()).isEqualTo("over_email_send_rate_limit");
    assertThat(a.header("Retry-After")).isNotBlank();
  }

  // ---------- T11/T19 recover indistinguível (corpo e ordem de grandeza do tempo)
  @Test
  void recover_conta_existente_e_inexistente_tem_mesmo_corpo_e_tempo_comparavel() throws Exception {
    List<Double> existe = new ArrayList<>();
    List<Double> nao = new ArrayList<>();
    String corpoE = null;
    String corpoN = null;
    api().post("/auth/v1/recover", Map.of("email", "aquecimento@example.fr"));
    for (int i = 0; i < 12; i++) {
      limiter.reset(); // isolar do limite: queremos medir o caminho, não o 429
      String e = email();
      cadastra(e);
      long t0 = System.nanoTime();
      Api.Resp r1 = api().post("/auth/v1/recover", Map.of("email", e));
      existe.add((System.nanoTime() - t0) / 1e6);
      limiter.reset();
      t0 = System.nanoTime();
      Api.Resp r2 = api().post("/auth/v1/recover", Map.of("email", email()));
      nao.add((System.nanoTime() - t0) / 1e6);
      corpoE = r1.raw();
      corpoN = r2.raw();
      assertThat(r1.status()).isEqualTo(r2.status());
    }
    assertThat(corpoE).isEqualTo(corpoN);
    double mE = mediana(existe);
    double mN = mediana(nao);
    fr.habitafrance.Medicao.registra(
        String.format("T11 recover: mediana existente=%.1f ms inexistente=%.1f ms", mE, mN));
    assertThat(Math.abs(mE - mN)).as("diferença das medianas (ms)").isLessThan(4.0);
  }

  // ---------- T14 tempo de login
  @Test
  void login_com_email_inexistente_gasta_o_mesmo_tempo_de_senha_errada() throws Exception {
    String e = email();
    cadastra(e);
    api().login(e, "errada-aquecimento");
    List<Double> erradas = new ArrayList<>();
    List<Double> fantasmas = new ArrayList<>();
    for (int i = 0; i < 9; i++) {
      limiter.reset();
      loginDelay.reset(); // o atraso progressivo do par (IP, conta) não é o que se mede aqui
      long t0 = System.nanoTime();
      api().login(e, "senha-errada-" + i);
      erradas.add((System.nanoTime() - t0) / 1e6);
      // a conta fica bloqueada após 5 falhas; o tempo continua sendo o de uma verificação (hash
      // fictício)
      limiter.reset();
      t0 = System.nanoTime();
      api().login(email(), "senha-errada-" + i);
      fantasmas.add((System.nanoTime() - t0) / 1e6);
    }
    double mE = mediana(erradas);
    double mF = mediana(fantasmas);
    fr.habitafrance.Medicao.registra(
        String.format("T14 login: mediana senha-errada=%.1f ms email-inexistente=%.1f ms", mE, mF));
    assertThat(mF).as("e-mail inexistente também gasta um hash argon2id").isGreaterThan(15.0);
    assertThat(Math.abs(mE - mF)).as("diferença das medianas (ms)").isLessThan(15.0);
  }

  // ---------- T19 (30/11): signup de e-mail novo e de e-mail existente — corpo e tempo
  // indistinguíveis
  @Test
  void signup_conta_nova_e_existente_tem_formato_igual_e_tempo_comparavel() throws Exception {
    String existente = email();
    cadastra(existente);
    api().signup("aquecimento@example.fr", SENHA, Map.of());
    registra("aquecimento@example.fr");
    List<Double> novos = new ArrayList<>();
    List<Double> existentes = new ArrayList<>();
    for (int i = 0; i < 9; i++) {
      limiter.reset();
      String novo = email();
      long t0 = System.nanoTime();
      Api.Resp a = api().signup(novo, SENHA, Map.of("full_name", "X"));
      novos.add((System.nanoTime() - t0) / 1e6);
      registra(novo);
      limiter.reset();
      t0 = System.nanoTime();
      Api.Resp b = api().signup(existente, SENHA, Map.of("full_name", "X"));
      existentes.add((System.nanoTime() - t0) / 1e6);
      assertThat(a.status()).isEqualTo(200);
      assertThat(b.status()).isEqualTo(200);
      assertThat(b.body().propertyNames()).isEqualTo(a.body().propertyNames());
    }
    double mN = mediana(novos);
    double mE = mediana(existentes);
    fr.habitafrance.Medicao.registra(
        String.format("T19 signup: mediana conta-nova=%.1f ms email-existente=%.1f ms", mN, mE));
    assertThat(Math.abs(mN - mE)).as("diferença das medianas (ms)").isLessThan(25.0);
    assertThat(Math.min(mN, mE)).as("piso de latência").isGreaterThanOrEqualTo(110.0);
  }

  private static double mediana(List<Double> v) {
    List<Double> c = new ArrayList<>(v);
    Collections.sort(c);
    return c.get(c.size() / 2);
  }

  // ---------- CORS estrito e cabeçalhos
  @Test
  void cors_so_aceita_a_origem_da_lista_e_nunca_credenciais() throws Exception {
    MockHttpServletResponse ok =
        mvc.perform(
                options("/auth/v1/token")
                    .header("Origin", "http://localhost:44785")
                    .header("Access-Control-Request-Method", "POST")
                    .header(
                        "Access-Control-Request-Headers",
                        "authorization,apikey,content-type,x-client-info,x-supabase-api-version,x-supabase-client-platform,x-supabase-client-platform-version,x-retry-count"))
            .andReturn()
            .getResponse();
    assertThat(ok.getStatus()).isEqualTo(200);
    assertThat(ok.getHeader("Access-Control-Allow-Origin")).isEqualTo("http://localhost:44785");
    assertThat(ok.getHeader("Access-Control-Allow-Credentials")).isNull();
    // o navegador só envia o pedido real se o preflight LISTAR todos os cabeçalhos que o
    // supabase_flutter manda
    assertThat(ok.getHeader("Access-Control-Allow-Headers").toLowerCase())
        .contains(
            "authorization",
            "apikey",
            "content-type",
            "x-client-info",
            "x-supabase-api-version",
            "x-supabase-client-platform",
            "x-supabase-client-platform-version",
            "x-retry-count");

    MockHttpServletResponse mau =
        mvc.perform(
                options("/auth/v1/token")
                    .header("Origin", "https://evil.example")
                    .header("Access-Control-Request-Method", "POST"))
            .andReturn()
            .getResponse();
    assertThat(mau.getStatus()).isEqualTo(403);
    assertThat(mau.getHeader("Access-Control-Allow-Origin")).isNull();

    MockHttpServletResponse real =
        mvc.perform(
                post("/auth/v1/token?grant_type=password")
                    .header("Origin", "https://evil.example")
                    .contentType("application/json")
                    .content("{}"))
            .andReturn()
            .getResponse();
    assertThat(real.getStatus()).isEqualTo(403);
    assertThat(real.getHeader("Access-Control-Allow-Origin")).isNull();
  }

  @Test
  void cabecalhos_de_seguranca_em_toda_resposta_inclusive_erro() throws Exception {
    for (MockHttpServletResponse r :
        new MockHttpServletResponse[] {
          mvc.perform(
                  org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(
                          "/auth/v1/health")
                      .secure(true))
              .andReturn()
              .getResponse(),
          mvc.perform(
                  org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(
                          "/auth/v1/user")
                      .secure(true))
              .andReturn()
              .getResponse()
        }) {
      assertThat(r.getHeader("X-Content-Type-Options")).isEqualTo("nosniff");
      assertThat(r.getHeader("X-Frame-Options")).isEqualTo("DENY");
      assertThat(r.getHeader("Referrer-Policy")).isEqualTo("no-referrer");
      assertThat(r.getHeader("Content-Security-Policy"))
          .contains("default-src 'none'")
          .contains("frame-ancestors 'none'");
      assertThat(r.getHeader("Cache-Control")).contains("no-store");
      assertThat(r.getHeader("Strict-Transport-Security")).contains("max-age=31536000");
      assertThat(r.getHeader("Permissions-Policy")).isNotBlank();
      assertThat(r.getHeader("x-supabase-api-version")).isEqualTo("2024-01-01");
      assertThat(r.getHeader("Server")).isNull();
    }
  }

  // ---------- tamanho
  @Test
  void corpo_acima_de_16_kib_e_413_sem_chegar_ao_controller() throws Exception {
    Api.Resp r =
        api()
            .postRaw(
                "/auth/v1/signup",
                "{\"email\":\"a@b.fr\",\"password\":\"" + "x".repeat(17 * 1024) + "\"}",
                null);
    assertThat(r.status()).isEqualTo(413);
    assertThat(r.code()).isEqualTo("request_too_large");
  }

  // ---------- logs: nenhum segredo
  @Test
  void logs_nao_contem_senha_token_hash_nem_email(CapturedOutput saida) throws Exception {
    String e = email();
    Api.Resp s = cadastra(e);
    api().login(e, "errada-para-o-log");
    loginDelay.reset();
    api().login(e, SENHA);
    api().post("/auth/v1/recover", Map.of("email", e));
    api().post("/auth/v1/redeem", Map.of("token", "token-no-log-123"));
    // E4c: a sessão LIMITADA, a primeira senha e o link de confirmação também não vazam
    limiter.reset(); // os baldes por IP do teste são minúsculos (4 / 2)
    loginDelay.reset();
    String e2 = email();
    api().signupEmailOnly(e2, Map.of("full_name", "Nome Sensivel"));
    registra(e2);
    String[] conf = ottDoTexto(ultimoEmail(backgroundMock, e2));
    Api.Resp lim = api().post("/auth/v1/redeem", Map.of("token", conf[0], "kind", conf[1]));
    String senhaNova = "PrimeiraSenhaNoLog#77";
    assertThat(lim.status()).isEqualTo(200);
    assertThat(api().setPassword(lim.body().path("access_token").asString(), senhaNova).status())
        .isEqualTo(200);
    limiter.reset();
    api().refresh("refresh-no-log-123");
    api().get("/auth/v1/user", "jwt-ruim");
    api().postRaw("/auth/v1/token?grant_type=password", "{lixo", null);
    String log = saida.getAll();
    for (String segredo :
        List.of(
            SENHA,
            "errada-para-o-log",
            s.body().path("access_token").asString(),
            s.body().path("refresh_token").asString(),
            "$argon2id",
            "token-no-log-123",
            "refresh-no-log-123",
            "jwt-ruim",
            conf[0],
            senhaNova,
            lim.body().path("access_token").asString(),
            lim.body().path("refresh_token").asString(),
            e2,
            e)) {
      assertThat(log)
          .as("log vazou: " + segredo.substring(0, Math.min(8, segredo.length())))
          .doesNotContain(segredo);
    }
  }
}
