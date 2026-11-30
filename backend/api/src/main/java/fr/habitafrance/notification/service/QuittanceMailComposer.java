package fr.habitafrance.notification.service;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;

import fr.habitafrance.notification.model.QuittanceDocument;
import fr.habitafrance.shared.mail.MailDocument;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import org.springframework.stereotype.Component;

/** « Votre quittance / reçu est disponible »: sem montante e sem coordenada bancária. */
@Component
public class QuittanceMailComposer {
  private static final DateTimeFormatter MOIS =
      DateTimeFormatter.ofPattern("MMMM yyyy", Locale.FRANCE);

  public MailMessage compose(
      Email to,
      QuittanceDocument doc,
      LocalDate echeance,
      String bien,
      String bailleur,
      String firstName,
      boolean pending,
      String appBase) {
    String mois = echeance == null ? "" : MOIS.format(echeance);
    String libelle =
        switch (doc) {
          case DEPOT -> "reçu de dépôt de garantie";
          case QUITTANCE -> "quittance" + (mois.isEmpty() ? "" : " de " + mois);
          case RECU -> "reçu de paiement" + (mois.isEmpty() ? "" : " de " + mois);
        };
    MailDocument d =
        MailDocument.of("Document disponible")
            .greeting(firstName)
            .paragraph(
                text("Votre "),
                bold(libelle),
                text(bien.isBlank() ? "" : " pour "),
                bold(bien),
                text(" est disponible dans votre espace "),
                bold("Finances"),
                text("."));
    if (pending) {
      d.paragraph(
          bold("Activez d'abord votre compte HabitaFrance"),
          text(
              " avec l'e-mail d'invitation que vous avez reçu"
                  + (bailleur.isBlank()
                      ? ""
                      : " (sinon, demandez à " + bailleur + " de vous le renvoyer)")
                  + "."));
    } else if (!appBase.isEmpty()) {
      d.button(appBase + "/", "Ouvrir mon espace Finances");
    }
    return d.build(
        to, "Votre " + libelle + " est disponible" + (bien.isBlank() ? "" : " — " + bien));
  }
}
