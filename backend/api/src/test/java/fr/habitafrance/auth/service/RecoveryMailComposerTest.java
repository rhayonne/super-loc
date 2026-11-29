package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.junit.jupiter.api.Test;

class RecoveryMailComposerTest {
  @Test
  void texto_em_frances_com_validade_e_aviso_de_uso_unico() {
    MailMessage m =
        new RecoveryMailComposer()
            .compose(Email.of("a@b.fr"), "https://app/?ott=x&k=recovery", 3600);
    assertThat(m.subject()).isEqualTo("Réinitialisation de votre mot de passe HabitaFrance");
    assertThat(m.text())
        .contains("1 heure")
        .contains("une seule fois")
        .contains("https://app/?ott=x&k=recovery");
    assertThat(m.html()).contains("une seule fois");
  }
}
