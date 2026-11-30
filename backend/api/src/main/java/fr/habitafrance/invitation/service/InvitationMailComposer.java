package fr.habitafrance.invitation.service;

import fr.habitafrance.invitation.model.InvitationKind;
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
 * E-mails de acesso em francês: convite/lembrete (nomeia o bailleur, o bien, a data do EDL e a
 * validade do link) e redefinição. NENHUMA senha em nenhum deles: o link é o único segredo.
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
    return compose(
        InvitationKind.INVITE,
        to,
        fullName,
        bailleur,
        immeuble,
        chambre,
        dateEntreeIso,
        link,
        ttlSeconds);
  }

  public MailMessage compose(
      InvitationKind kind,
      Email to,
      Optional<String> fullName,
      String bailleur,
      Optional<String> immeuble,
      Optional<String> chambre,
      Optional<String> dateEntreeIso,
      String link,
      long ttlSeconds) {
    if (kind == InvitationKind.RESET) {
      return composeReset(to, fullName, link, ttlSeconds);
    }
    String validade = DurationFr.format(ttlSeconds);
    Optional<String> data = dateEntreeIso.flatMap(InvitationMailComposer::dateFr);
    String bonjour = fullName.map(n -> "Bonjour " + n + ",").orElse("Bonjour,");
    String bien =
        immeuble
            .map(i -> "pour le logement « " + i + chambre.map(c -> " — " + c).orElse("") + " »")
            .orElse("");
    String rappel = kind == InvitationKind.REMINDER ? "Rappel : " : "";
    String assunto = rappel + bailleur + " vous invite à rejoindre HabitaFrance";

    StringBuilder txt = new StringBuilder(bonjour).append("\n\n");
    txt.append(bailleur)
        .append(" vous invite à créer votre compte HabitaFrance")
        .append(bien.isEmpty() ? "" : " " + bien)
        .append(".\n");
    // a data é a do ÉTAT DES LIEUX (o início do bail ainda não é conhecido ao convidar)
    data.ifPresent(d -> txt.append("Date de l'état des lieux : ").append(d).append(".\n"));
    txt.append("\nOuvrez ce lien pour choisir votre mot de passe et activer votre compte :\n")
        .append(link)
        .append("\n\n");
    txt.append("Ce lien est valable ")
        .append(validade)
        .append(" et ne peut être utilisé qu'une seule fois.\n");
    txt.append("S'il ne fonctionne plus, demandez à ")
        .append(bailleur)
        .append(" de vous renvoyer l'invitation.\n");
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
            html.append("<p>Date de l'état des lieux : <strong>")
                .append(MailLayout.esc(d))
                .append("</strong></p>"));
    html.append(MailLayout.button(link, "Choisir mon mot de passe"));
    html.append("<p>Ce lien est valable ")
        .append(MailLayout.esc(validade))
        .append(" et ne peut être utilisé qu'une seule fois.</p>");
    html.append("<p>S'il ne fonctionne plus, demandez à ")
        .append(MailLayout.esc(bailleur))
        .append(" de vous renvoyer l'invitation.</p>");
    html.append("<p>Si vous n'attendiez pas cette invitation, ignorez ce message.</p>");
    return new MailMessage(
        to,
        fr.habitafrance.shared.mail.MailSubject.clean(assunto),
        MailLayout.wrap("Invitation HabitaFrance", html.toString()),
        txt.toString());
  }

  /** Redefinição pedida por um administrador para uma conta já ativada. */
  public MailMessage composeReset(
      Email to, Optional<String> fullName, String link, long ttlSeconds) {
    String validade = DurationFr.format(ttlSeconds);
    String bonjour = fullName.map(n -> "Bonjour " + n + ",").orElse("Bonjour,");
    String txt =
        bonjour
            + "\n\nUne réinitialisation de mot de passe a été demandée pour votre compte HabitaFrance.\n"
            + "Ouvrez ce lien pour définir votre nouveau mot de passe :\n"
            + link
            + "\n\nCe lien est à usage unique et valable "
            + validade
            + ".\nSi vous n'avez pas demandé cette réinitialisation, ignorez cet e-mail — votre mot de passe actuel reste inchangé.\n";
    String html =
        "<p>"
            + MailLayout.esc(bonjour)
            + "</p><p>Une réinitialisation de mot de passe a été demandée pour votre compte "
            + "<strong>HabitaFrance</strong>.</p>"
            + MailLayout.button(link, "Définir mon nouveau mot de passe")
            + "<p>Ce lien est à usage unique et valable "
            + MailLayout.esc(validade)
            + ".</p><p>Si vous n'avez pas demandé cette réinitialisation, ignorez cet e-mail — votre"
            + " mot de passe actuel reste inchangé.</p>";
    return new MailMessage(
        to,
        "Réinitialisation de votre accès — HabitaFrance",
        MailLayout.wrap("Réinitialisation de votre accès", html),
        txt);
  }
}
