package fr.habitafrance.invitation.service;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.shared.model.Email;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class InvitationMailComposerTest {
  private final InvitationMailComposer composer = new InvitationMailComposer();

  @Test
  void formata_a_data_em_frances_e_ignora_data_invalida() {
    assertThat(InvitationMailComposer.dateFr("2027-03-01")).contains("1 mars 2027");
    assertThat(InvitationMailComposer.dateFr("2027-13-45")).isEmpty();
    assertThat(InvitationMailComposer.dateFr("")).isEmpty();
  }

  @Test
  void sem_nome_do_bien_nem_data_o_texto_continua_coerente() {
    var m =
        composer.compose(
            Email.of("a@b.fr"),
            Optional.empty(),
            "Agence Soleil",
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            "https://app/?ott=x&k=invite",
            3600);
    assertThat(m.text())
        .contains("Agence Soleil")
        .contains("1 heure")
        .doesNotContain("null")
        .doesNotContain("Optional");
    assertThat(m.subject()).contains("Agence Soleil");
  }
}
