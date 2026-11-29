package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.support.Api;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * T10: reuso FORA da janela revoga a família e a revogação PERSISTE (armadilha do @Transactional, §
 * 16.1).
 */
@SpringBootTest(properties = "api.auth.refresh-reuse-seconds=0")
@AutoConfigureMockMvc
@ActiveProfiles("test")
class RefreshReuseIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Test
  void reuso_fora_da_janela_devolve_already_used_e_a_sessao_inteira_fica_revogada()
      throws Exception {
    Api.Resp s = cadastra(email());
    String r1 = s.body().path("refresh_token").asString();
    Api.Resp r2 = api().refresh(r1);
    assertThat(r2.status()).isEqualTo(200);
    String at2 = r2.body().path("access_token").asString();
    assertThat(api().get("/auth/v1/user", at2).status()).isEqualTo(200);

    Api.Resp reuso = api().refresh(r1);
    assertThat(reuso.status()).isEqualTo(400);
    assertThat(reuso.code()).isEqualTo("refresh_token_already_used");

    // o commit da revogação sobreviveu à exceção: nem o access nem o refresh novos servem mais
    assertThat(api().get("/auth/v1/user", at2).status()).isEqualTo(403);
    assertThat(api().refresh(r2.body().path("refresh_token").asString()).code())
        .isEqualTo("refresh_token_not_found");
  }
}
