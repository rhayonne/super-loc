package fr.habitafrance.shared.mail;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.config.AppProperties;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class LinkFactoryTest {
  private final LinkFactory fabrica =
      new LinkFactory(
          new AppProperties(
              "https://app.habitafrance.fr",
              List.of("https://app.habitafrance.fr", "http://localhost:44785"),
              null,
              false,
              null));
  private final String token = "tok_EN-123";

  @Test
  void sem_redirect_usa_a_raiz_do_app_com_ott_e_kind() {
    assertThat(fabrica.build(Optional.empty(), token, "recovery"))
        .isEqualTo("https://app.habitafrance.fr/?ott=tok_EN-123&k=recovery");
  }

  @Test
  void aceita_redirect_de_origem_permitida_preservando_o_marcador_recovery() {
    assertThat(fabrica.build(Optional.of("http://localhost:44785/?recovery=1"), token, "invite"))
        .isEqualTo("http://localhost:44785/?recovery=1&ott=tok_EN-123&k=invite");
  }

  @Test
  void descarta_origens_nao_permitidas_e_formatos_perigosos() {
    String padrao = "https://app.habitafrance.fr/?ott=tok_EN-123&k=recovery";
    for (String ruim :
        List.of(
            "https://evil.example/?x=1",
            "javascript:alert(1)",
            "https://app.habitafrance.fr@evil.example/",
            "//evil.example",
            "ftp://app.habitafrance.fr/",
            "nao é url")) {
      assertThat(fabrica.build(Optional.of(ruim), token, "recovery")).as(ruim).isEqualTo(padrao);
    }
  }

  @Test
  void remove_fragmento_do_redirect() {
    assertThat(fabrica.build(Optional.of("https://app.habitafrance.fr/#frag"), token, "recovery"))
        .isEqualTo("https://app.habitafrance.fr/?ott=tok_EN-123&k=recovery");
  }
}
