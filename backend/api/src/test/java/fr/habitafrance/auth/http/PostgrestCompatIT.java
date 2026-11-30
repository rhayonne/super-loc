package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.support.Api;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * O JWT emitido pelo backend tem de ser aceito pelo PostgREST real (mesma chave HS256) e a
 * revogação (logout/ban) tem de valer na hora pelo hook pre_request (T7/T18 ponta a ponta).
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class PostgrestCompatIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  private static final String REST = System.getenv().getOrDefault("PGRST_URL", "http://rest:3000");
  private final HttpClient http = HttpClient.newHttpClient();

  private int rest(String path, String bearer) throws Exception {
    HttpRequest.Builder b = HttpRequest.newBuilder(URI.create(REST + path));
    if (bearer != null) {
      b.header("Authorization", "Bearer " + bearer);
    }
    return http.send(b.build(), HttpResponse.BodyHandlers.ofString()).statusCode();
  }

  private String restBody(String path, String bearer) throws Exception {
    HttpRequest r =
        HttpRequest.newBuilder(URI.create(REST + path))
            .header("Authorization", "Bearer " + bearer)
            .build();
    return http.send(r, HttpResponse.BodyHandlers.ofString()).body();
  }

  @Test
  void jwt_do_backend_vale_no_postgrest_e_o_logout_derruba_na_hora() throws Exception {
    Api.Resp s = cadastra(email());
    String at = s.body().path("access_token").asString();
    String id = s.body().path("user").path("id").asString();

    assertThat(rest("/Users_Client?select=id", at)).isEqualTo(200);
    assertThat(restBody("/Users_Client?select=id", at)).contains(id);

    assertThat(api().post("/auth/v1/logout", null, at).status()).isEqualTo(204);
    assertThat(rest("/Users_Client?select=id", at))
        .as("pre_request: sessão revogada")
        .isEqualTo(401);
  }

  @Test
  void banimento_vale_no_postgrest_e_no_backend_ao_mesmo_tempo() throws Exception {
    Api.Resp s = cadastra(email());
    String at = s.body().path("access_token").asString();
    users.ban(
        fr.habitafrance.auth.model.UserId.of(s.body().path("user").path("id").asString()),
        java.util.Optional.of(java.time.Instant.now().plusSeconds(3600)));
    assertThat(rest("/Users_Client?select=id", at)).isEqualTo(401);
    assertThat(api().get("/auth/v1/user", at).status()).isEqualTo(403);
  }

  @Test
  void jwt_forjado_e_recusado_pelo_postgrest_tambem() throws Exception {
    Api.Resp s = cadastra(email());
    String sub = s.body().path("user").path("id").asString();
    String sid = JwtForge.sessionIdOf(s.body().path("access_token").asString());
    assertThat(rest("/Users_Client?select=id", JwtForge.none(sub, sid))).isEqualTo(401);
    assertThat(
            rest(
                "/Users_Client?select=id",
                JwtForge.signed(sub, sid, "authenticated", "authenticated", 900, "y".repeat(80))))
        .isEqualTo(401);
    assertThat(
            rest(
                "/Users_Client?select=id",
                JwtForge.signed(
                    sub, sid, "authenticated", "authenticated", -300, JwtForge.secret())))
        .isEqualTo(401);
  }

  @Test
  void signup_hostil_nao_vira_super_admin_no_banco_real() throws Exception {
    String email = email();
    Api.Resp ok =
        api().signup(email, SENHA, Map.of("full_name", "Mal", "type_code", "super_admin"));
    assertThat(ok.status()).isEqualTo(200);
    registra(email);
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    Api.Resp s = api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    String at = s.body().path("access_token").asString();
    String corpo =
        restBody("/Users_Client?select=active,type:User_Types_Reference!type_user_id(code)", at);
    assertThat(corpo).contains("locataire").doesNotContain("super_admin");
  }
}
