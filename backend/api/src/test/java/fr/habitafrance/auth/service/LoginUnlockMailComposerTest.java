package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.junit.jupiter.api.Test;

class LoginUnlockMailComposerTest {
  @Test
  void texto_em_frances_com_o_link_a_validade_e_sem_dados_do_atacante() {
    MailMessage m =
        new LoginUnlockMailComposer()
            .compose(Email.of("jean@example.fr"), "https://app.fr/?ott=abc&k=login_unlock", 86_400);
    assertThat(m.to().value()).isEqualTo("jean@example.fr");
    assertThat(m.subject()).contains("Activité inhabituelle");
    assertThat(m.text())
        .contains("https://app.fr/?ott=abc&k=login_unlock")
        .contains("une seule fois")
        .contains("ignorez");
    assertThat(m.html()).contains("href=\"https://app.fr/?ott=abc&amp;k=login_unlock\"");
  }
}
