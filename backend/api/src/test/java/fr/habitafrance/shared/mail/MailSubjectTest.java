package fr.habitafrance.shared.mail;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class MailSubjectTest {
  @Test
  void remove_quebras_de_linha_anti_injecao_de_cabecalho() {
    String ls = String.valueOf((char) 0x2028);
    assertThat(MailSubject.clean("Bonjour\r\nBcc: evil@x.fr" + ls + "x"))
        .doesNotContain("\n", "\r", ls);
  }

  @Test
  void limita_o_tamanho_e_trata_nulo() {
    assertThat(MailSubject.clean("a".repeat(500))).hasSize(200);
    assertThat(MailSubject.clean(null)).isEmpty();
    assertThat(MailSubject.clean("  curto  ")).isEqualTo("curto");
  }
}
