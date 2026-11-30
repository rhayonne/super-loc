package fr.habitafrance.notification.service;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;

import fr.habitafrance.shared.mail.MailDocument;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import java.util.Optional;
import org.springframework.stereotype.Component;

/** « Votre compte HabitaFrance est activé » (conteúdo 100 % do servidor). */
@Component
public class ActivationMailComposer {
  public MailMessage compose(
      Email to, String fullName, String appBase, Optional<String> support, String loginEmail) {
    MailDocument d =
        MailDocument.of("Votre compte HabitaFrance est activé")
            .greeting(fullName)
            .paragraph(
                text(
                    "Votre compte a été validé par un administrateur : vous pouvez désormais accéder à"
                        + " votre espace."))
            .button(appBase + "/", "Accéder à mon espace")
            .paragraph(
                bold("Pour bien démarrer"),
                text(
                    " — le manuel utilisateur décrit chaque écran de la plateforme : ajouter un"
                        + " immeuble et ses chambres, publier une annonce, réaliser un état des lieux,"
                        + " générer un bail et suivre les loyers."))
            .button(appBase + "/manual/index.html", "Consulter le manuel utilisateur");
    support.ifPresent(
        s ->
            d.paragraph(
                bold("Une question ?"),
                text(" Écrivez à " + s + ", un administrateur vous répondra.")));
    return d.fact("Identifiant de connexion", loginEmail)
        .build(to, "Votre compte HabitaFrance est activé");
  }
}
