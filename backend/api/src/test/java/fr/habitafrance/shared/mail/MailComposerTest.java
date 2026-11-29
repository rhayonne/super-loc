package fr.habitafrance.shared.mail;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class MailComposerTest {

  @Test
  void duracao_em_frances() {
    assertThat(DurationFr.format(86_400)).isEqualTo("24 heures");
    assertThat(DurationFr.format(3_600)).isEqualTo("1 heure");
    assertThat(DurationFr.format(1_800)).isEqualTo("30 minutes");
    assertThat(DurationFr.format(60)).isEqualTo("1 minute");
    assertThat(DurationFr.format(172_800)).isEqualTo("2 jours");
    assertThat(DurationFr.format(86_400 * 1L + 1)).isEqualTo("24 heures");
  }

  @Test
  void layout_escapa_conteudo_dinamico_e_nao_executa_html_injetado() {
    String html =
        MailLayout.wrap("Titre <b>", "<p>" + MailLayout.esc("<script>alert(1)</script>") + "</p>");
    assertThat(html)
        .doesNotContain("<script>")
        .contains("&lt;script&gt;")
        .contains("Titre &lt;b&gt;");
  }
}
