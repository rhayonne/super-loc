package fr.habitafrance.fichier.http;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.ApiApplication;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;

/**
 * Sem a chave de recibos o resto da API segue de pé e /storage/v1 responde 503 (e o preflight
 * passa).
 */
@SpringBootTest(properties = {"api.storage.signing-key="})
@AutoConfigureMockMvc
@ActiveProfiles("test")
class StorageDisabledIT extends StorageHttpSupport {

  @Test
  void sem_configuracao_as_rotas_de_arquivos_dao_503_e_o_resto_da_api_segue_de_pe()
      throws Exception {
    World.Actor a = world.actor("locataire", null);
    assertThat(api.get("/auth/v1/health", null).status()).isEqualTo(200);
    Api.Resp r = uploadUrl(a.token(), "chambres", "image/png", 10);
    assertThat(r.status()).isEqualTo(503);
    assertThat(r.body().path("code").asString()).isEqualTo("storage_unavailable");
    assertThat(r.body().path("error").asString()).isNotBlank();
    assertThat(
            api.get("/storage/v1/object/documents/signatures/" + a.id() + "/x.png", a.token())
                .status())
        .isEqualTo(503);
    // sem JWT continua 401 (a autenticação vem antes) e o preflight de CORS passa
    assertThat(api.post("/storage/v1/object/upload-url", Map.of()).status()).isEqualTo(401);
    assertThat(
            mvc.perform(
                    org.springframework.test.web.servlet.request.MockMvcRequestBuilders.options(
                            "/storage/v1/object/upload-url")
                        .header("Origin", "http://localhost:44785")
                        .header("Access-Control-Request-Method", "POST"))
                .andReturn()
                .getResponse()
                .getStatus())
        .isEqualTo(200);
  }

  @Test
  void chave_presente_mas_fraca_impede_a_partida() {
    assertThatThrownBy(
            () ->
                new SpringApplicationBuilder(ApiApplication.class)
                    .web(WebApplicationType.NONE)
                    .run(
                        "--spring.main.lazy-initialization=true",
                        "--api.auth.jwt-secret=" + "j".repeat(64),
                        "--api.storage.signing-key=curta",
                        "--spring.datasource.url=jdbc:postgresql://localhost:1/x")
                    .close())
        .hasStackTraceContaining("STORAGE_SIGNING_KEY");
  }
}
