package fr.habitafrance.shared.mail;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;
import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.model.Email;
import org.junit.jupiter.api.Test;

/** Todo campo dinâmico é escapado (anti-injeção HTML) e o texto puro não traz tags. */
class MailDocumentTest {
  private static final String ATAQUE = "<script>alert(1)</script><a href=\"http://evil\">x</a> & '";

  @Test
  void escapa_titulo_saudacao_paragrafos_negrito_e_fatos() {
    MailMessage m =
        MailDocument.of("Titre " + ATAQUE)
            .greeting("Jean " + ATAQUE)
            .paragraph(text("a " + ATAQUE), bold("b " + ATAQUE))
            .fact("Libellé " + ATAQUE, "valeur " + ATAQUE)
            .note("note " + ATAQUE)
            .build(Email.of("a@example.fr"), "Assunto");
    assertThat(m.html()).doesNotContain("<script", "<a href=\"http://evil", "alert(1)</script>");
    assertThat(m.html()).contains("&lt;script&gt;");
    assertThat(m.html()).contains("&amp;");
    assertThat(m.text()).doesNotContain("<strong>", "<p>");
  }

  @Test
  void fatos_vazios_sao_omitidos_e_saudacao_sem_nome() {
    MailMessage m =
        MailDocument.of("T")
            .greeting(" ")
            .fact("Vazio", "  ")
            .fact("Cheio", "x")
            .build(Email.of("a@example.fr"), "S");
    assertThat(m.text()).contains("Bonjour,").doesNotContain("Vazio").contains("Cheio : x");
    assertThat(m.html()).doesNotContain("Vazio");
  }

  @Test
  void botao_so_com_link_http_e_atributo_escapado() {
    MailMessage ok =
        MailDocument.of("T")
            .button("https://app.example.fr/", "Ouvrir")
            .build(Email.of("a@example.fr"), "S");
    assertThat(ok.html()).contains("href=\"https://app.example.fr/\"");
    assertThat(ok.text()).contains("https://app.example.fr/");
    MailMessage perigoso =
        MailDocument.of("T")
            .button("javascript:alert(1)", "Clique")
            .button("https://x.fr/\"><script>", "Clique 2")
            .build(Email.of("a@example.fr"), "S");
    assertThat(perigoso.html()).doesNotContain("javascript:").doesNotContain("\"><script>");
  }

  @Test
  void assunto_sem_quebra_de_linha() {
    MailMessage m =
        MailDocument.of("T").build(Email.of("a@example.fr"), "Olá\r\nBcc: evil@example.fr");
    assertThat(m.subject()).doesNotContain("\r", "\n");
  }
}
