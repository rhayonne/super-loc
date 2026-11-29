package fr.habitafrance.auth.service;

import fr.habitafrance.shared.mail.DurationFr;
import fr.habitafrance.shared.mail.MailLayout;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.springframework.stereotype.Component;

/**
 * E-mail « Mot de passe oublié » em francês. O link só vai aqui (nunca em resposta HTTP nem em
 * log).
 */
@Component
public class RecoveryMailComposer {

  public MailMessage compose(Email to, String link, long ttlSeconds) {
    String validade = DurationFr.format(ttlSeconds);
    String assunto = "Réinitialisation de votre mot de passe HabitaFrance";
    String texto =
        "Bonjour,\n\nVous avez demandé la réinitialisation de votre mot de passe HabitaFrance.\n"
            + "Ouvrez ce lien pour choisir un nouveau mot de passe :\n"
            + link
            + "\n\nCe lien est valable "
            + validade
            + " et ne peut être utilisé qu'une seule fois.\n"
            + "Si vous n'êtes pas à l'origine de cette demande, ignorez simplement ce message.\n";
    String html =
        MailLayout.wrap(
            "Réinitialisation de votre mot de passe",
            "<p>Bonjour,</p><p>Vous avez demandé la réinitialisation de votre mot de passe HabitaFrance.</p>"
                + MailLayout.button(link, "Choisir un nouveau mot de passe")
                + "<p>Ce lien est valable "
                + MailLayout.esc(validade)
                + " et ne peut être utilisé qu'une seule fois.</p>"
                + "<p>Si vous n'êtes pas à l'origine de cette demande, ignorez simplement ce message.</p>");
    return new MailMessage(to, assunto, html, texto);
  }
}
