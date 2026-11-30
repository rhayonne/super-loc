package fr.habitafrance.auth.service;

import fr.habitafrance.shared.mail.DurationFr;
import fr.habitafrance.shared.mail.MailLayout;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.springframework.stereotype.Component;

/**
 * E-mail « Activité inhabituelle » (francês): muitas tentativas de connexion ratées. Sem IP, sem
 * localisation, sem nada do atacante. O link só vai aqui (nunca em resposta HTTP nem em log).
 */
@Component
public class LoginUnlockMailComposer {

  public MailMessage compose(Email to, String link, long ttlSeconds) {
    String validade = DurationFr.format(ttlSeconds);
    String texto =
        "Bonjour,\n\nNous avons détecté de nombreuses tentatives de connexion ratées sur votre compte"
            + " HabitaFrance. Par sécurité, la connexion par mot de passe est suspendue.\n"
            + "Si c'est vous, ouvrez ce lien pour retrouver l'accès immédiatement :\n"
            + link
            + "\n\nCe lien est valable "
            + validade
            + " et ne peut être utilisé qu'une seule fois. Nous vous conseillons ensuite de changer votre"
            + " mot de passe.\n"
            + "Si ce n'est pas vous, ignorez simplement ce message : personne d'autre ne peut ouvrir ce lien.\n";
    String html =
        MailLayout.wrap(
            "Activité inhabituelle sur votre compte",
            "<p>Bonjour,</p><p>Nous avons détecté de nombreuses tentatives de connexion ratées sur votre"
                + " compte HabitaFrance. Par sécurité, la connexion par mot de passe est suspendue.</p>"
                + MailLayout.button(link, "Retrouver l'accès à mon compte")
                + "<p>Ce lien est valable "
                + MailLayout.esc(validade)
                + " et ne peut être utilisé qu'une seule fois. Nous vous conseillons ensuite de changer"
                + " votre mot de passe.</p><p>Si ce n'est pas vous, ignorez simplement ce message :"
                + " personne d'autre ne peut ouvrir ce lien.</p>");
    return new MailMessage(to, "Activité inhabituelle sur votre compte HabitaFrance", html, texto);
  }
}
