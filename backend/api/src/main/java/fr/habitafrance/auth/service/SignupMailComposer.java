package fr.habitafrance.auth.service;

import fr.habitafrance.shared.mail.DurationFr;
import fr.habitafrance.shared.mail.MailLayout;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.model.Email;
import org.springframework.stereotype.Component;

/**
 * E-mails do cadastro público (francês): confirmação (link de uso único) e o aviso « vous avez déjà
 * un compte » (SEM nenhum token: só orienta a entrar ou a usar « Mot de passe oublié »).
 */
@Component
public class SignupMailComposer {

  public MailMessage confirmation(Email to, String link, long ttlSeconds) {
    String validade = DurationFr.format(ttlSeconds);
    String texto =
        "Bonjour,\n\nPour terminer la création de votre compte HabitaFrance, confirmez votre adresse"
            + " e-mail en ouvrant ce lien, puis choisissez votre mot de passe :\n"
            + link
            + "\n\nCe lien est valable "
            + validade
            + " et ne peut être utilisé qu'une seule fois.\n"
            + "Si vous n'êtes pas à l'origine de cette inscription, ignorez simplement ce message.\n";
    String html =
        MailLayout.wrap(
            "Confirmez votre adresse e-mail",
            "<p>Bonjour,</p><p>Pour terminer la création de votre compte HabitaFrance, confirmez votre"
                + " adresse e-mail, puis choisissez votre mot de passe.</p>"
                + MailLayout.button(link, "Confirmer et choisir mon mot de passe")
                + "<p>Ce lien est valable "
                + MailLayout.esc(validade)
                + " et ne peut être utilisé qu'une seule fois.</p>"
                + "<p>Si vous n'êtes pas à l'origine de cette inscription, ignorez simplement ce"
                + " message.</p>");
    return new MailMessage(to, "Confirmez votre adresse e-mail — HabitaFrance", html, texto);
  }

  public MailMessage alreadyRegistered(Email to, String appLink) {
    String texto =
        "Bonjour,\n\nQuelqu'un vient de tenter de créer un compte HabitaFrance avec cette adresse e-mail,"
            + " mais vous avez déjà un compte.\n"
            + "Connectez-vous ici : "
            + appLink
            + "\nVous avez oublié votre mot de passe ? Utilisez « Mot de passe oublié » sur la page de"
            + " connexion.\n"
            + "Si vous n'êtes pas à l'origine de cette demande, ignorez simplement ce message : votre compte"
            + " n'a pas été modifié.\n";
    String html =
        MailLayout.wrap(
            "Vous avez déjà un compte",
            "<p>Bonjour,</p><p>Quelqu'un vient de tenter de créer un compte HabitaFrance avec cette"
                + " adresse e-mail, mais <strong>vous avez déjà un compte</strong>.</p>"
                + MailLayout.button(appLink, "Me connecter")
                + "<p>Vous avez oublié votre mot de passe ? Utilisez « Mot de passe oublié » sur la page"
                + " de connexion.</p><p>Si vous n'êtes pas à l'origine de cette demande, ignorez simplement"
                + " ce message : votre compte n'a pas été modifié.</p>");
    return new MailMessage(to, "Vous avez déjà un compte HabitaFrance", html, texto);
  }
}
