package fr.habitafrance.notification.service;

import static fr.habitafrance.shared.mail.MailDocument.bold;
import static fr.habitafrance.shared.mail.MailDocument.text;

import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.notification.model.EdlEvent;
import fr.habitafrance.shared.mail.MailDocument;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.springframework.stereotype.Component;

/** E-mails de notify-edl. Todo texto dinâmico é escapado pelo {@link MailDocument}. */
@Component
public class EdlMailComposer {
  private static final Pattern ISO = Pattern.compile("^(\\d{4})-(\\d{2})-(\\d{2})");

  /** Para o proprietário: {@code accepte} e {@code addition}. */
  public MailMessage toOwner(
      Email to,
      EdlEvent event,
      EdlContext edl,
      String who,
      Optional<String> comodo,
      Optional<String> texte) {
    String tipo = edl.isSortie() ? "de sortie" : "d'entrée";
    String immeuble = edl.immeubleName();
    MailDocument d;
    String assunto;
    if (event == EdlEvent.ADDITION) {
      assunto = "Nouvel avenant à un état des lieux" + (immeuble.isEmpty() ? "" : " — " + immeuble);
      d =
          MailDocument.of("Nouvel avenant")
              .greeting(edl.ownerFullName())
              .paragraph(
                  bold(who),
                  text(" a ajouté un élément à l'état des lieux " + tipo),
                  text(immeuble.isEmpty() ? "." : " de "),
                  bold(immeuble),
                  text(immeuble.isEmpty() ? "" : "."));
      comodo.filter(c -> !c.isBlank()).ifPresent(c -> d.paragraph(bold("Comodo :"), text(" " + c)));
      texte
          .filter(t -> !t.isBlank())
          .ifPresent(t -> d.paragraph(bold("Observation :"), text(" " + t)));
      d.paragraph(
          text(
              "Connectez-vous à HabitaFrance et ouvrez l'état des lieux concerné, onglet « Avenants »,"
                  + " pour consulter l'ajout (photo éventuelle incluse)."));
    } else {
      assunto = "État des lieux accepté" + (immeuble.isEmpty() ? "" : " — " + immeuble);
      d =
          MailDocument.of("État des lieux accepté")
              .greeting(edl.ownerFullName())
              .paragraph(
                  bold(who),
                  text(" a "),
                  bold("accepté et signé"),
                  text(" l'état des lieux " + tipo),
                  text(immeuble.isEmpty() ? "." : " de "),
                  bold(immeuble),
                  text(immeuble.isEmpty() ? "" : "."))
              .paragraph(text("Connectez-vous à HabitaFrance pour consulter le document signé."));
    }
    return d.note("Notification automatique — HabitaFrance.").build(to, assunto);
  }

  /**
   * Para locatário(s) ou para a outra parte do bail: {@code a_signer}, {@code bail_a_signer},
   * {@code bail_signe}.
   */
  public MailMessage toParty(
      Email to,
      EdlEvent event,
      EdlContext edl,
      String firstName,
      boolean pending,
      String bailleur,
      String otherParty,
      boolean toTenants,
      String appBase) {
    boolean sortie = edl.isSortie();
    String tipo = sortie ? "de sortie" : "d'entrée";
    String bien = edl.bienLabel();
    String data =
        sortie ? edl.dateEtatLieuxText() : orElse(edl.dateDebutBailText(), edl.dateEtatLieuxText());
    boolean pendingAccount = pending && event != EdlEvent.BAIL_SIGNE;
    String heading;
    String assunto;
    String cta;
    MailDocument d;
    switch (event) {
      case A_SIGNER -> {
        heading = "État des lieux à signer";
        assunto = "État des lieux à signer" + suffix(bien);
        cta = "Consulter et signer";
        d =
            MailDocument.of(heading)
                .greeting(firstName)
                .paragraph(
                    text(bailleur.isBlank() ? "Votre bailleur " : "Votre bailleur "),
                    bold(bailleur),
                    text(" attend votre signature sur l'état des lieux " + tipo + " de "),
                    bien.isBlank() ? text("votre logement") : bold(bien),
                    text(". Il ne reste plus qu'à le relire et le signer."));
      }
      case BAIL_A_SIGNER -> {
        heading = "Bail à signer";
        assunto = "Bail à signer" + suffix(bien);
        cta = "Signer le bail";
        d =
            MailDocument.of(heading)
                .greeting(firstName)
                .paragraph(
                    otherParty.isBlank() ? text("L'autre partie") : bold(otherParty),
                    text(" a signé le bail de "),
                    bien.isBlank() ? text("votre logement") : bold(bien),
                    text(". Il ne manque plus que votre signature."));
      }
      default -> {
        heading = "Bail signé par les deux parties";
        assunto = "Bail signé" + suffix(bien);
        cta = edl.nbEcheances() > 0 ? "Voir mes échéances" : "Ouvrir HabitaFrance";
        d =
            MailDocument.of(heading)
                .greeting(firstName)
                .paragraph(
                    text("Le bail de "),
                    bien.isBlank() ? text("votre logement") : bold(bien),
                    text(" est désormais signé par les deux parties"),
                    otherParty.isBlank()
                        ? text(".")
                        : text(" (dernière signature : " + otherParty + ")."));
      }
    }
    d.fact(toTenants ? "Bailleur" : "Locataire", otherParty)
        .fact("Bien", bien)
        .fact(sortie ? "Date de sortie" : "Date d'entrée", frDate(data));
    if (pendingAccount) {
      // sem gerar link de ativação (invalidaria o do convite) e sem botão (login impossível)
      d.paragraph(
          bold(
              "Vous avez reçu un e-mail d'invitation pour activer votre compte HabitaFrance : activez-le d'abord, puis connectez-vous pour signer."));
      d.paragraph(
          text(
              "Si le lien de cette invitation a expiré, demandez à "
                  + (bailleur.isBlank() ? "votre bailleur" : bailleur)
                  + " de vous la renvoyer."));
    } else {
      switch (event) {
        case A_SIGNER ->
            d.paragraph(
                text("Connectez-vous à HabitaFrance, rubrique "),
                bold("« État des lieux »"),
                text(", pour consulter le document et l'accepter."));
        case BAIL_A_SIGNER ->
            d.paragraph(
                text(
                    "Ouvrez l'état des lieux concerné pour relire le bail et y apposer votre signature."));
        default ->
            d.paragraph(
                edl.nbEcheances() > 0
                    ? text(
                        "Les échéances (dépôt de garantie et loyers) sont disponibles dans la rubrique « Finances ».")
                    : text(
                        "Les échéances seront créées dès que la fiche du bail sera complète (date de début,"
                            + " loyer et durée)."));
      }
      if (!appBase.isEmpty()) {
        d.button(appBase + "/", cta);
      }
    }
    return d.note("Notification automatique — HabitaFrance.").build(to, assunto);
  }

  private static String suffix(String bien) {
    return bien.isBlank() ? "" : " — " + bien;
  }

  private static String orElse(String a, String b) {
    return a != null && !a.isBlank() ? a : b;
  }

  /** {@code 2026-12-05} -> {@code 05/12/2026}; outro formato -> vazio. */
  static String frDate(String iso) {
    if (iso == null) {
      return "";
    }
    Matcher m = ISO.matcher(iso);
    return m.find() ? m.group(3) + "/" + m.group(2) + "/" + m.group(1) : "";
  }
}
