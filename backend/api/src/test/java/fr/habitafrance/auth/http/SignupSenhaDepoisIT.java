package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Map;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * E4c / decisão 1 (ADVERSO): a senha só existe DEPOIS de o dono confirmar o e-mail, e a sessão do
 * link de confirmação é LIMITADA (nem o PostgREST nem as rotas do backend a aceitam).
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class SignupSenhaDepoisIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired RateLimiter limiter;
  @Autowired SessionRepository sessions;

  private static final String REST = System.getenv().getOrDefault("PGRST_URL", "http://rest:3000");
  private final HttpClient http = HttpClient.newHttpClient();

  @BeforeEach
  void zera() {
    limiter.reset();
  }

  private int rest(String bearer) throws Exception {
    HttpRequest r =
        HttpRequest.newBuilder(URI.create(REST + "/Users_Client?select=id"))
            .header("Authorization", "Bearer " + bearer)
            .build();
    return http.send(r, HttpResponse.BodyHandlers.ofString()).statusCode();
  }

  /** signup + link: devolve a resposta do /redeem (sessão LIMITADA). */
  private Api.Resp confirma(String email) throws Exception {
    assertThat(api().signupEmailOnly(email, Map.of("full_name", "Dono")).status()).isEqualTo(200);
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    return api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
  }

  @Test
  void a_senha_do_atacante_enviada_no_signup_nunca_entra_nem_antes_nem_depois() throws Exception {
    String vitima = email();
    // o atacante cadastra o e-mail da vítima mandando a SUA senha
    Api.Resp ataque = api().signup(vitima, "SenhaDoAtacante#1", Map.of("full_name", "Vítima"));
    registra(vitima);
    assertThat(ataque.status()).isEqualTo(200);
    assertThat(api().login(vitima, "SenhaDoAtacante#1").code()).isEqualTo("invalid_credentials");
    loginDelay.reset();

    // a vítima (dona da caixa) confirma e escolhe a sua senha
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, vitima));
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(api().setPassword(red.body().path("access_token").asString(), SENHA).status())
        .isEqualTo(200);

    loginDelay.reset();
    assertThat(api().login(vitima, "SenhaDoAtacante#1").code())
        .as("a senha do atacante nunca existiu")
        .isEqualTo("invalid_credentials");
    loginDelay.reset();
    assertThat(api().login(vitima, SENHA).status()).isEqualTo(200);
  }

  @Test
  void sessao_limitada_nao_acessa_postgrest_nem_funcoes_nem_put_user_nem_troca_de_senha()
      throws Exception {
    Api.Resp red = confirma(email());
    String limitado = red.body().path("access_token").asString();
    String refresh = red.body().path("refresh_token").asString();

    assertThat(rest(limitado)).as("PostgREST (pre_request)").isEqualTo(401);
    assertThat(api().post("/functions/v1/log-connection", Map.of(), limitado).status())
        .as("/functions/v1/*: o jwt limitado não vale como chamador")
        .isEqualTo(401);
    assertThat(
            api().put("/auth/v1/user", Map.of("data", Map.of("full_name", "X")), limitado).status())
        .isEqualTo(403);
    assertThat(
            api()
                .post(
                    "/auth/v1/password/change", Map.of("new_password", "OutraSenha#2026"), limitado)
                .status())
        .as("troca sem a senha atual não é para a sessão limitada")
        .isEqualTo(403);
    // o que a sessão limitada PODE: ler o usuário e sair
    assertThat(api().get("/auth/v1/user", limitado).status()).isEqualTo(200);

    // o refresh preserva a limitação
    Api.Resp novo = api().refresh(refresh);
    assertThat(novo.status()).isEqualTo(200);
    assertThat(rest(novo.body().path("access_token").asString())).isEqualTo(401);
    assertThat(
            api()
                .post(
                    "/functions/v1/log-connection",
                    Map.of(),
                    novo.body().path("access_token").asString())
                .status())
        .isEqualTo(401);

    assertThat(api().post("/auth/v1/logout", null, limitado).status()).isEqualTo(204);
    assertThat(api().get("/auth/v1/user", limitado).status()).isEqualTo(403);
  }

  @Test
  void a_sessao_limitada_dura_30_minutos_e_nao_30_dias() throws Exception {
    Api.Resp red = confirma(email());
    String sid = JwtForge.sessionIdOf(red.body().path("access_token").asString());
    var info = sessions.info(new SessionId(java.util.UUID.fromString(sid))).orElseThrow();
    assertThat(Duration.between(info.createdAt(), info.notAfter()).toMinutes()).isEqualTo(30);
  }

  @Test
  void a_primeira_senha_so_vale_uma_vez_e_so_com_a_sessao_limitada() throws Exception {
    Api.Resp red = confirma(email());
    String limitado = red.body().path("access_token").asString();

    // senha fraca: 422 e a sessão continua útil
    Api.Resp fraca = api().setPassword(limitado, "curta");
    assertThat(fraca.status()).isEqualTo(422);
    assertThat(fraca.code()).isEqualTo("weak_password");

    Api.Resp ok = api().setPassword(limitado, SENHA);
    assertThat(ok.status()).isEqualTo(200);
    String normal = ok.body().path("access_token").asString();
    assertThat(rest(normal)).as("a sessão nova é normal").isEqualTo(200);

    // replay com o MESMO token limitado: a sessão morreu
    assertThat(api().setPassword(limitado, "SenhaDeOutraPessoa#9").status()).isEqualTo(403);
    // sessão normal não usa a rota
    assertThat(api().setPassword(normal, "SenhaDeOutraPessoa#9").status()).isEqualTo(403);
    // a senha continua a primeira
    loginDelay.reset();
    assertThat(api().login(ok.body().path("user").path("email").asString(), SENHA).status())
        .isEqualTo(200);
    // sem token: 401
    assertThat(api().post("/auth/v1/password/set", Map.of("password", SENHA), null).status())
        .isEqualTo(401);
  }

  @Test
  void link_de_confirmacao_e_de_uso_unico_expira_e_o_novo_cadastro_mata_o_anterior()
      throws Exception {
    String email = email();
    api().signupEmailOnly(email, Map.of());
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", "recovery")).code())
        .as("tipo errado não consome")
        .isEqualTo("otp_expired");
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).status())
        .isEqualTo(200);
    assertThat(api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).code())
        .isEqualTo("otp_expired");
  }

  @Test
  void
      quem_confirmou_e_abandonou_sem_senha_pode_pedir_outro_link_e_conta_com_senha_so_recebe_aviso()
          throws Exception {
    String email = email();
    confirma(email); // confirmou e foi embora sem escolher a senha
    limiter.reset();
    api().signupEmailOnly(email, Map.of());
    MailMessage novo = ultimoEmail(backgroundMock, email);
    assertThat(novo.text()).contains("k=confirmation");
    String[] t = ottDoTexto(novo);
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(api().setPassword(red.body().path("access_token").asString(), SENHA).status())
        .isEqualTo(200);

    limiter.reset();
    api().signupEmailOnly(email, Map.of());
    MailMessage aviso = ultimoEmail(backgroundMock, email);
    assertThat(aviso.subject()).contains("déjà un compte");
    assertThat(aviso.text()).doesNotContain("ott=");
  }

  @Test
  void link_de_confirmacao_velho_de_conta_que_ja_definiu_a_senha_por_recuperacao_e_recusado()
      throws Exception {
    String email = email();
    api().signupEmailOnly(email, Map.of());
    registra(email);
    String[] conf = ottDoTexto(ultimoEmail(backgroundMock, email));
    // o dono usa « mot de passe oublié » em vez do link de confirmação
    api().post("/auth/v1/recover", Map.of("email", email));
    String[] rec = ottDoTexto(ultimoEmail(backgroundMock, email));
    Api.Resp red = api().post("/auth/v1/redeem", Map.of("token", rec[0], "kind", rec[1]));
    assertThat(
            api()
                .post(
                    "/auth/v1/password/change",
                    Map.of("new_password", SENHA),
                    red.body().path("access_token").asString())
                .status())
        .isEqualTo(200);
    // o link de confirmação antigo morreu (e, se sobrasse, o serviço recusa sem abrir sessão)
    Api.Resp velho = api().post("/auth/v1/redeem", Map.of("token", conf[0], "kind", conf[1]));
    assertThat(velho.status()).isEqualTo(400);
    assertThat(velho.code()).isEqualTo("otp_expired");
  }

  @Test
  void signup_neutro_corpo_e_formato_iguais_para_nova_pendente_e_existente() throws Exception {
    String pendente = email();
    api().signupEmailOnly(pendente, Map.of());
    registra(pendente);
    String existente = email();
    cadastra(existente);
    limiter.reset();
    String novo = email();
    Api.Resp a = api().signupEmailOnly(novo, Map.of("full_name", "A"));
    registra(novo);
    Api.Resp b = api().signupEmailOnly(pendente, Map.of("full_name", "B"));
    Api.Resp c = api().signupEmailOnly(existente, Map.of("full_name", "C"));
    for (Api.Resp r : new Api.Resp[] {a, b, c}) {
      assertThat(r.status()).isEqualTo(200);
      assertThat(r.body().propertyNames()).isEqualTo(a.body().propertyNames());
      assertThat(r.body().has("access_token")).isFalse();
    }
    UserId realPendente =
        users.findForLogin(fr.habitafrance.shared.model.Email.of(pendente)).orElseThrow().id();
    assertThat(b.body().path("id").asString()).isNotEqualTo(realPendente.toString());
  }
}
