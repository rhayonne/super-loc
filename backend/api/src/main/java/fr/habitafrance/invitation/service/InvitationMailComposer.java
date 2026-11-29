package fr.habitafrance.invitation.service;

import fr.habitafrance.shared.mail.DurationFr;
import fr.habitafrance.shared.mail.MailLayout;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.Locale;
import java.util.Optional;
import org.springframework.stereotype.Component;

/**
 * E-mail de convite em francês: nomeia o bailleur, o bien e a data (se conhecida) e a validade do
 * link.
 */
@Component
public class InvitationMailComposer {
  private static final DateTimeFormatter FR =
      DateTimeFormatter.ofPattern("d MMMM yyyy", Locale.FRANCE);

  static Optional<String> dateFr(String iso) {
    try {
      return Optional.of(LocalDate.parse(iso).format(FR));
    } catch (DateTimeParseException | NullPointerException e) {
      return Optional.empty();
    }
  }

  public MailMessage compose(
      Email to,
      Optional<String> fullName,
      String bailleur,
      Optional<String> immeuble,
      Optional<String> chambre,
      Optional<String> dateEntreeIso,
      String link,
      long ttlSeconds) {
    String validade = DurationFr.format(ttlSeconds);
    Optional<String> data = dateEntreeIso.flatMap(InvitationMailComposer::dateFr);
    String bonjour = fullName.map(n -> "Bonjour " + n + ",").orElse("Bonjour,");
    String bien =
        immeuble
            .map(i -> "pour le logement « " + i + chambre.map(c -> " — " + c).orElse("") + " »")
            .orElse("");
    String assunto = bailleur + " vous invite à rejoindre HabitaFrance";

    StringBuilder txt = new StringBuilder(bonjour).append("\n\n");
    txt.append(bailleur)
        .append(" vous invite à créer votre compte HabitaFrance")
        .append(bien.isEmpty() ? "" : " " + bien)
        .append(".\n");
    data.ifPresent(d -> txt.append("Date d'entrée prévue : ").append(d).append(".\n"));
    txt.append("\nOuvrez ce lien pour choisir votre mot de passe et activer votre compte :\n")
        .append(link)
        .append("\n\n");
    txt.append("Ce lien est valable ")
        .append(validade)
        .append(" et ne peut être utilisé qu'une seule fois.\n");
    txt.append("Si vous n'attendiez pas cette invitation, ignorez ce message.\n");

    StringBuilder html = new StringBuilder("<p>").append(MailLayout.esc(bonjour)).append("</p>");
    html.append("<p><strong>")
        .append(MailLayout.esc(bailleur))
        .append("</strong> vous invite à créer votre compte HabitaFrance");
    if (!bien.isEmpty()) {
      html.append(' ').append(MailLayout.esc(bien));
    }
    html.append(".</p>");
    data.ifPresent(
        d ->
            html.append("<p>Date d'entrée prévue : <strong>")
                .append(MailLayout.esc(d))
                .append("</strong></p>"));
    html.append(MailLayout.button(link, "Choisir mon mot de passe"));
    html.append("<p>Ce lien est valable ")
        .append(MailLayout.esc(validade))
        .append(" et ne peut être utilisé qu'une seule fois.</p>");
    html.append("<p>Si vous n'attendiez pas cette invitation, ignorez ce message.</p>");
    return new MailMessage(
        to, assunto, MailLayout.wrap("Invitation HabitaFrance", html.toString()), txt.toString());
  }
}
