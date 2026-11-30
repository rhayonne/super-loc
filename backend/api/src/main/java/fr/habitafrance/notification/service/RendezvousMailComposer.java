package fr.habitafrance.notification.service;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;

import fr.habitafrance.notification.model.VisiteContext;
import fr.habitafrance.shared.mail.MailDocument;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import java.util.Map;
import java.util.stream.Stream;
import org.springframework.stereotype.Component;

/** Convite para um rendez-vous (horários em Europe/Paris, como o público do produto). */
@Component
public class RendezvousMailComposer {
  private static final ZoneId PARIS = ZoneId.of("Europe/Paris");
  private static final DateTimeFormatter QUAND =
      DateTimeFormatter.ofPattern("EEEE dd MMMM yyyy 'à' HH:mm", Locale.FRANCE).withZone(PARIS);
  private static final DateTimeFormatter HEURE =
      DateTimeFormatter.ofPattern("HH:mm", Locale.FRANCE).withZone(PARIS);
  private static final DateTimeFormatter JOUR =
      DateTimeFormatter.ofPattern("dd/MM/yyyy", Locale.FRANCE).withZone(PARIS);
  private static final Map<String, String> TYPES =
      Map.of(
          "etat_des_lieux_entree", "État des lieux — entrée",
          "etat_des_lieux_sortie", "État des lieux — sortie",
          "visite_entree", "Visite",
          "visite", "Visite",
          "reparation", "Réparation",
          "autre", "Rendez-vous");

  public MailMessage compose(Email to, VisiteContext v) {
    String type = TYPES.getOrDefault(v.typeVisite(), "Rendez-vous");
    String quand = v.heureDebut() == null ? "" : QUAND.format(v.heureDebut());
    String fin = v.heureFin() == null ? "" : HEURE.format(v.heureFin());
    String lieu =
        Stream.of(v.immeubleName(), v.immeubleAddress())
            .filter(s -> s != null && !s.isBlank())
            .reduce((a, b) -> a + " — " + b)
            .orElse("");
    String invite = firstNonBlank(v.inviteNom(), v.nomVisiteur());
    String emetteur = v.ownerFullName() == null ? "" : v.ownerFullName().strip();
    String sujet =
        "Rendez-vous — "
            + type
            + (v.heureDebut() == null ? "" : " le " + JOUR.format(v.heureDebut()));
    MailDocument d =
        MailDocument.of("Vous avez un rendez-vous")
            .greeting(invite)
            .paragraph(
                emetteur.isEmpty() ? text("Vous") : bold(emetteur),
                text(
                    emetteur.isEmpty()
                        ? " avez un rendez-vous :"
                        : " vous propose un rendez-vous :"))
            .fact("Type", type)
            .fact("Quand", quand + (fin.isEmpty() ? "" : " → " + fin))
            .fact("Lieu", lieu)
            .fact("Organisateur", emetteur)
            .fact("Notes", v.notes());
    return d.build(to, sujet);
  }

  private static String firstNonBlank(String a, String b) {
    return a != null && !a.isBlank() ? a : b == null ? "" : b;
  }
}
