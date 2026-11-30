package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * Contrato HTTP de ponta a ponta (MockMvc + sandbox Postgres como app_api). Formato do gotrue-dart.
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AuthFlowIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired RateLimiter limiter;

  @BeforeEach
  void zera() {
    limiter.reset();
  }

  // ---------- signup / sessão / user
  @Test
  void signup_e_neutro_sem_sessao_e_o_login_so_depois_de_confirmar_o_email() throws Exception {
    String email = email();
    Api.Resp r = api().signup(email, SENHA, Map.of("full_name", "Jean Test"));
    registra(email);
    assertThat(r.status()).isEqualTo(200);
    assertThat(r.header("x-supabase-api-version")).isEqualTo("2024-01-01");
    assertThat(r.body().has("access_token")).as("nenhuma sessão no signup").isFalse();
    assertThat(r.body().has("refresh_token")).isFalse();
    assertThat(r.body().path("email").asString()).isEqualTo(email);
    assertThat(r.body().path("aud").asString()).isEqualTo("authenticated");
    assertThat(r.body().path("identities").isArray()).isTrue();
    assertThat(r.body().path("user_metadata").size()).as("não ecoa metadata").isZero();

    // antes de confirmar: senha CERTA => email_not_confirmed; senha ERRADA => genérico
    Api.Resp antes = api().login(email, SENHA);
    assertThat(antes.status()).isEqualTo(400);
    assertThat(antes.code()).isEqualTo("email_not_confirmed");
    assertThat(api().login(email, "senhaErrada123").code()).isEqualTo("invalid_credentials");

    // o link do e-mail (uso único) confirma e abre a sessão
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    assertThat(t[1]).isEqualTo("confirmation");
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("token_type").asString()).isEqualTo("bearer");
    assertThat(red.body().path("refresh_token").asString()).hasSize(43);
    assertThat(red.body().path("user").path("email").asString()).isEqualTo(email);
    assertThat(red.body().path("user").path("user_metadata").path("full_name").asString())
        .isEqualTo("Jean Test");
    assertThat(red.body().path("user").path("email_confirmed_at").isNull()).isFalse();
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0])).code())
        .isEqualTo("otp_expired");
    loginDelay.reset(); // a falha de senha errada acima atrasou o par (IP, conta) por 1 s
    assertThat(api().login(email, SENHA).status()).isEqualTo(200);
  }

  /** T19 (decisão 30/11): e-mail novo e e-mail já cadastrado são INDISTINGUÍVEIS por fora. */
  @Test
  void signup_de_email_existente_e_neutro_mesmo_formato_e_outro_email_sem_token() throws Exception {
    String existente = email();
    cadastra(existente); // confirmada
    String novo = email();
    loginDelay.reset();
    limiter.reset();
    Api.Resp a = api().signup(novo, SENHA, Map.of("full_name", "Novo"));
    registra(novo);
    Api.Resp b =
        api().signup(existente.toUpperCase(), "OutraSenha#99", Map.of("full_name", "Intruso"));
    assertThat(a.status()).isEqualTo(200);
    assertThat(b.status()).isEqualTo(200);
    assertThat(b.body().propertyNames()).isEqualTo(a.body().propertyNames());
    assertThat(b.body().path("user_metadata").size())
        .isEqualTo(a.body().path("user_metadata").size());
    // id de fachada: o do existente NÃO é o id real
    String realId =
        users
            .findForLogin(fr.habitafrance.shared.model.Email.of(existente))
            .orElseThrow()
            .id()
            .toString();
    assertThat(b.body().path("id").asString()).isNotEqualTo(realId);

    // quem já tem conta recebe um e-mail DIFERENTE, sem token; a senha NÃO mudou
    var aviso = ultimoEmail(backgroundMock, existente);
    assertThat(aviso.subject()).contains("déjà un compte");
    assertThat(aviso.text()).doesNotContain("ott=");
    assertThat(api().login(existente, SENHA).status()).isEqualTo(200);
    assertThat(api().login(existente, "OutraSenha#99").code()).isEqualTo("invalid_credentials");
  }

  @Test
  void signup_senha_fraca_e_email_invalido_continuam_422() throws Exception {
    Api.Resp fraca = api().signup(email(), "curta", Map.of());
    assertThat(fraca.status()).isEqualTo(422);
    assertThat(fraca.code()).isEqualTo("weak_password");
    assertThat(fraca.body().path("weak_password").path("reasons").get(0).asString())
        .isEqualTo("length");
    assertThat(api().signup("nao-e-email", SENHA, Map.of()).code())
        .isEqualTo("email_address_invalid");
  }

  @Test
  void signup_repetido_do_mesmo_email_tem_429_igual_para_qualquer_endereco() throws Exception {
    String existente = email();
    cadastra(existente);
    limiter.reset();
    String fantasma = email();
    api().signup(existente, SENHA, Map.of());
    api().signup(fantasma, SENHA, Map.of());
    registra(fantasma);
    Api.Resp a = api().signup(existente, SENHA, Map.of());
    Api.Resp b = api().signup(fantasma, SENHA, Map.of());
    assertThat(a.status()).isEqualTo(429);
    assertThat(b.status()).isEqualTo(429);
    assertThat(a.code()).isEqualTo("over_email_send_rate_limit");
    assertThat(b.code()).isEqualTo(a.code());
  }

  @Test
  void signup_de_conta_ainda_nao_confirmada_reenvia_o_link_e_o_ultimo_cadastro_define_a_senha()
      throws Exception {
    String email = email();
    api().signup(email, SENHA, Map.of());
    registra(email);
    limiter.reset();
    api().signup(email, "NovaSenha#2026", Map.of());
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).status())
        .isEqualTo(200);
    assertThat(api().login(email, "NovaSenha#2026").status()).isEqualTo(200);
    assertThat(api().login(email, SENHA).code()).isEqualTo("invalid_credentials");
  }

  @Test
  void recuperar_a_senha_de_conta_nao_confirmada_tambem_confirma_o_email() throws Exception {
    String email = email();
    api().signup(email, SENHA, Map.of());
    registra(email);
    api().post("/auth/v1/recover", Map.of("email", email));
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    assertThat(t[1]).isEqualTo("recovery");
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(api().login(email, SENHA).status()).isEqualTo(200);
  }

  @Test
  void get_user_e_put_user_so_muda_o_nome() throws Exception {
    Api.Resp s = cadastra(email());
    String at = s.body().path("access_token").asString();
    Api.Resp u = api().get("/auth/v1/user", at);
    assertThat(u.status()).isEqualTo(200);
    assertThat(u.body().path("id").asString())
        .isEqualTo(s.body().path("user").path("id").asString());

    Api.Resp p =
        api()
            .put(
                "/auth/v1/user",
                Map.of(
                    "data",
                    Map.of(
                        "full_name",
                        "Outro Nome",
                        "needs_completion",
                        true,
                        "type_code",
                        "super_admin")),
                at);
    assertThat(p.status()).isEqualTo(200);
    assertThat(p.body().path("user_metadata").path("full_name").asString()).isEqualTo("Outro Nome");
    assertThat(p.body().path("user_metadata").has("type_code")).isFalse();
    assertThat(p.body().path("user_metadata").path("needs_completion").asBoolean(true)).isFalse();

    Api.Resp comSenha = api().put("/auth/v1/user", Map.of("password", "outraSenha123"), at);
    assertThat(comSenha.status()).isEqualTo(422);
    assertThat(comSenha.code()).isEqualTo("reauthentication_needed");
  }

  // ---------- login (resposta idêntica)
  @Test
  void login_ok_e_falhas_tem_corpo_identico_para_qualquer_causa() throws Exception {
    String email = email();
    cadastra(email);
    Api.Resp ok = api().login(email, SENHA);
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("user").path("email").asString()).isEqualTo(email);

    Api.Resp errada = api().login(email, "senhaErrada123");
    Api.Resp inexistente = api().login(email(), SENHA);
    Api.Resp invalido = api().login("nao-e-email", SENHA);
    for (Api.Resp r : new Api.Resp[] {errada, inexistente, invalido}) {
      assertThat(r.status()).isEqualTo(400);
      assertThat(r.code()).isEqualTo("invalid_credentials");
      assertThat(r.body().path("msg").asString()).isEqualTo("Invalid login credentials");
      assertThat(r.body().path("message").asString()).isEqualTo("Invalid login credentials");
    }
    assertThat(errada.raw()).isEqualTo(inexistente.raw());
  }

  @Test
  void banido_nao_loga_e_o_access_token_ja_emitido_morre_na_hora() throws Exception {
    String email = email();
    Api.Resp s = cadastra(email);
    String at = s.body().path("access_token").asString();
    var id = fr.habitafrance.auth.model.UserId.of(s.body().path("user").path("id").asString());
    users.ban(id, java.util.Optional.of(java.time.Instant.now().plusSeconds(3600)));

    assertThat(api().login(email, SENHA).code()).isEqualTo("invalid_credentials");
    Api.Resp u = api().get("/auth/v1/user", at);
    assertThat(u.status()).isEqualTo(403);
    assertThat(u.code()).isEqualTo("session_not_found");
    assertThat(api().refresh(s.body().path("refresh_token").asString()).status()).isEqualTo(400);
  }

  /** Decisão 30/11: atraso progressivo por (IP + conta); a conta NUNCA fica travada para o dono. */
  @Test
  void atacante_e_desacelerado_mas_o_dono_de_outro_ip_continua_entrando() throws Exception {
    String email = email();
    cadastra(email);
    String atacante = "198.51.100.66";
    Api.Resp primeira =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", email, "password", "errada-0-xxxxxx"),
                atacante);
    assertThat(primeira.status()).isEqualTo(400);
    assertThat(primeira.code()).isEqualTo("invalid_credentials");
    // tentativa imediata do MESMO ip/conta (ainda dentro do 1 s): 429 com Retry-After, antes de
    // gastar hash
    Api.Resp seguinte =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", email, "password", SENHA),
                atacante);
    assertThat(seguinte.status()).isEqualTo(429);
    assertThat(seguinte.header("Retry-After")).isNotBlank();
    // o atraso é do par (IP, conta): não toca no dono, que vem de outro IP
    Api.Resp dono =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", email, "password", SENHA),
                "203.0.113.77");
    assertThat(dono.status()).as("o dono legítimo continua entrando de outro IP").isEqualTo(200);
  }

  @Test
  void a_espera_dobra_a_cada_falha_do_mesmo_par_e_o_conta_inexistente_e_igual() throws Exception {
    String fantasma = email();
    String ip = "198.51.100.88";
    api()
        .postFromIp(
            "/auth/v1/token?grant_type=password",
            Map.of("email", fantasma, "password", "errada-1-xxxxx"),
            ip);
    Api.Resp r1 =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", fantasma, "password", "errada-2-xxxxx"),
                ip);
    assertThat(r1.status()).isEqualTo(429);
    assertThat(r1.header("Retry-After")).isEqualTo("1");
    Thread.sleep(1100);
    assertThat(
            api()
                .postFromIp(
                    "/auth/v1/token?grant_type=password",
                    Map.of("email", fantasma, "password", "errada-3-xxxxx"),
                    ip)
                .status())
        .isEqualTo(400);
    Api.Resp r2 =
        api()
            .postFromIp(
                "/auth/v1/token?grant_type=password",
                Map.of("email", fantasma, "password", "errada-4-xxxxx"),
                ip);
    assertThat(r2.status()).isEqualTo(429);
    assertThat(r2.header("Retry-After")).isEqualTo("2");
  }

  // ---------- refresh (T10)
  @Test
  void refresh_rotaciona_e_reuso_dentro_da_janela_de_10s_e_aceito() throws Exception {
    Api.Resp s = cadastra(email());
    String r1 = s.body().path("refresh_token").asString();
    Api.Resp r2 = api().refresh(r1);
    assertThat(r2.status()).isEqualTo(200);
    assertThat(r2.body().path("refresh_token").asString()).isNotEqualTo(r1).hasSize(43);
    assertThat(r2.body().path("user").path("id").asString())
        .isEqualTo(s.body().path("user").path("id").asString());
    assertThat(api().refresh(r1).status()).as("reuso dentro da janela").isEqualTo(200);
    assertThat(api().refresh("token-que-nao-existe").code()).isEqualTo("refresh_token_not_found");
  }

  // ---------- logout
  @Test
  void logout_global_local_e_others() throws Exception {
    String email = email();
    Api.Resp a = cadastra(email);
    Api.Resp b = api().login(email, SENHA);
    String ta = a.body().path("access_token").asString();
    String tb = b.body().path("access_token").asString();

    Api.Resp outros = api().post("/auth/v1/logout?scope=others", null, ta);
    assertThat(outros.status()).isEqualTo(204);
    assertThat(outros.raw()).isEmpty();
    assertThat(api().get("/auth/v1/user", ta).status()).isEqualTo(200);
    assertThat(api().get("/auth/v1/user", tb).status()).isEqualTo(403);

    assertThat(api().post("/auth/v1/logout", null, ta).status()).isEqualTo(204);
    assertThat(api().get("/auth/v1/user", ta).status()).isEqualTo(403);
    assertThat(api().post("/auth/v1/logout", null, ta).status()).as("idempotente").isEqualTo(204);
    assertThat(api().post("/auth/v1/logout?scope=xyz", null, tb).status()).isIn(401, 422, 403);
  }

  // ---------- recover → redeem → password/change
  @Test
  void recover_e_neutro_envia_so_para_conta_existente_e_o_link_serve_uma_vez() throws Exception {
    String email = email();
    cadastra(email);
    Api.Resp existe =
        api()
            .postWithParam(
                "/auth/v1/recover",
                Map.of("email", email),
                "redirect_to",
                "http://localhost:44785/?recovery=1");
    Api.Resp nao = api().post("/auth/v1/recover", Map.of("email", email()));
    assertThat(existe.status()).isEqualTo(200);
    assertThat(nao.status()).isEqualTo(200);
    assertThat(existe.raw()).isEqualTo(nao.raw());

    MailMessage m = ultimoEmail(mail, email);
    assertThat(m.subject()).contains("mot de passe");
    assertThat(m.text()).contains("http://localhost:44785/?recovery=1&ott=");
    String[] ott = ottDoTexto(m);
    assertThat(ott[1]).isEqualTo("recovery");

    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", ott[0], "kind", ott[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("kind").asString()).isEqualTo("recovery");
    assertThat(red.body().path("needs_completion").asBoolean(true)).isFalse();
    assertThat(red.body().path("access_token").asString()).isNotBlank();

    Api.Resp denovo = api().post("/auth/v1/redeem", Map.of("token", ott[0], "kind", ott[1]));
    assertThat(denovo.status()).isEqualTo(400);
    assertThat(denovo.code()).isEqualTo("otp_expired");

    // sessão de recovery recente troca a senha sem a atual; as outras sessões morrem
    Api.Resp antiga = api().login(email, SENHA);
    String novaSenha = "NovaSenhaForte#9";
    Api.Resp troca =
        api()
            .post(
                "/auth/v1/password/change",
                Map.of("new_password", novaSenha),
                red.body().path("access_token").asString());
    assertThat(troca.status()).isEqualTo(200);
    assertThat(api().get("/auth/v1/user", antiga.body().path("access_token").asString()).status())
        .isEqualTo(403);
    assertThat(api().login(email, SENHA).code()).isEqualTo("invalid_credentials");
    loginDelay.reset(); // a falha acima atrasa o par (IP, conta) por 1 s
    assertThat(api().login(email, novaSenha).status()).isEqualTo(200);
  }

  @Test
  void redeem_com_token_invalido_ou_tipo_errado_tem_a_mesma_resposta() throws Exception {
    String email = email();
    cadastra(email);
    api().post("/auth/v1/recover", Map.of("email", email));
    String[] ott = ottDoTexto(ultimoEmail(mail, email));
    Api.Resp tipoErrado = api().post("/auth/v1/redeem", Map.of("token", ott[0], "kind", "invite"));
    Api.Resp lixo = api().post("/auth/v1/redeem", Map.of("token", "lixo-qualquer-123"));
    assertThat(tipoErrado.status()).isEqualTo(400);
    assertThat(tipoErrado.raw()).isEqualTo(lixo.raw());
    // o tipo errado NÃO queimou o token
    assertThat(api().post("/auth/v1/redeem", Map.of("token", ott[0], "kind", "recovery")).status())
        .isEqualTo(200);
  }

  // ---------- troca de senha (T12)
  @Test
  void troca_de_senha_exige_a_atual_recusa_igual_e_revoga_as_outras_sessoes() throws Exception {
    String email = email();
    Api.Resp a = cadastra(email);
    Api.Resp b = api().login(email, SENHA);
    String ta = a.body().path("access_token").asString();
    String nova = "OutraSenhaBoa#42";

    assertThat(api().post("/auth/v1/password/change", Map.of("new_password", nova), ta).code())
        .isEqualTo("reauthentication_needed");
    assertThat(
            api()
                .post(
                    "/auth/v1/password/change",
                    Map.of("new_password", nova, "current_password", "errada-errada"),
                    ta)
                .code())
        .isEqualTo("invalid_credentials");
    loginDelay.reset(); // a senha atual errada atrasa o par (IP, conta) por 1 s
    assertThat(
            api()
                .post(
                    "/auth/v1/password/change",
                    Map.of("new_password", SENHA, "current_password", SENHA),
                    ta)
                .code())
        .isEqualTo("same_password");
    assertThat(
            api()
                .post(
                    "/auth/v1/password/change",
                    Map.of("new_password", "curta", "current_password", SENHA),
                    ta)
                .code())
        .isEqualTo("weak_password");

    Api.Resp ok =
        api()
            .post(
                "/auth/v1/password/change",
                Map.of("new_password", nova, "current_password", SENHA),
                ta);
    assertThat(ok.status()).isEqualTo(200);
    assertThat(api().get("/auth/v1/user", ta).status()).isEqualTo(200);
    assertThat(api().get("/auth/v1/user", b.body().path("access_token").asString()).status())
        .isEqualTo(403);
    assertThat(api().login(email, nova).status()).isEqualTo(200);
  }

  // ---------- T18 JWT forjado
  @Test
  void jwt_forjado_e_recusado_pelo_backend() throws Exception {
    Api.Resp s = cadastra(email());
    String sub = s.body().path("user").path("id").asString();
    String sid = JwtForge.sessionIdOf(s.body().path("access_token").asString());
    for (String ruim :
        new String[] {
          JwtForge.none(sub, sid),
          JwtForge.signed(sub, sid, "authenticated", "authenticated", 900, "x".repeat(80)),
          JwtForge.signed(sub, sid, "authenticated", "outra-aud", 900, JwtForge.secret()),
          JwtForge.signed(sub, sid, "authenticated", "authenticated", -300, JwtForge.secret()),
          JwtForge.signed(sub, sid, "service_role", "authenticated", 900, JwtForge.secret()),
          JwtForge.signed(sub, sid, "anon", "authenticated", 900, JwtForge.secret()),
          "lixo.lixo.lixo",
        }) {
      Api.Resp r = api().get("/auth/v1/user", ruim);
      assertThat(r.status()).isEqualTo(401);
      assertThat(r.code()).isEqualTo("bad_jwt");
    }
    Api.Resp semToken = api().get("/auth/v1/user", null);
    assertThat(semToken.status()).isEqualTo(401);
    // o token verdadeiro continua valendo
    assertThat(api().get("/auth/v1/user", s.body().path("access_token").asString()).status())
        .isEqualTo(200);
  }

  // ---------- T9 escalada
  @Test
  void signup_com_type_code_hostil_nao_vira_super_admin() throws Exception {
    String email = email();
    Api.Resp s =
        api()
            .signup(
                email,
                SENHA,
                Map.of(
                    "full_name", "Hacker", "type_code", "super_admin", "needs_completion", true));
    assertThat(s.status()).isEqualTo(200);
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.body().path("user").path("user_metadata").has("type_code")).isFalse();
    assertThat(
            red.body().path("user").path("user_metadata").path("needs_completion").asBoolean(true))
        .isFalse();
  }

  // ---------- borda
  @Test
  void rotas_protegidas_sem_token_401_metodo_errado_405_inexistente_404_e_health_publico()
      throws Exception {
    assertThat(api().get("/auth/v1/user", null).status()).isEqualTo(401);
    assertThat(api().post("/auth/v1/logout", null, null).status()).isEqualTo(401);
    assertThat(
            api()
                .post("/auth/v1/password/change", Map.of("new_password", "xxxxxxxx1"), null)
                .status())
        .isEqualTo(401);
    assertThat(api().get("/auth/v1/token", null).status()).isEqualTo(405);
    assertThat(api().get("/auth/v1/nada", null).status()).isEqualTo(404);
    assertThat(api().get("/auth/v1/nada", null).code()).isEqualTo("not_found");
    Api.Resp h = api().get("/auth/v1/health", null);
    assertThat(h.status()).isEqualTo(200);
    assertThat(h.raw()).doesNotContain("secret").doesNotContain("password");
  }

  @Test
  void erros_de_corpo_sao_4xx_neutros_sem_stack_trace() throws Exception {
    Api.Resp ruim = api().postRaw("/auth/v1/token?grant_type=password", "{nao e json", null);
    assertThat(ruim.status()).isEqualTo(400);
    assertThat(ruim.code()).isEqualTo("bad_json");
    assertThat(ruim.raw())
        .doesNotContain("Exception")
        .doesNotContain("at fr.")
        .doesNotContain("jackson");

    Api.Resp semCampos =
        api().post("/auth/v1/token?grant_type=password", Map.of("email", "a@b.fr"));
    assertThat(semCampos.status()).isEqualTo(422);
    assertThat(semCampos.code()).isEqualTo("validation_failed");

    assertThat(api().post("/auth/v1/token?grant_type=outro", Map.of()).code())
        .isEqualTo("validation_failed");
    assertThat(api().post("/auth/v1/token", Map.of()).status()).isEqualTo(422);
  }
}
