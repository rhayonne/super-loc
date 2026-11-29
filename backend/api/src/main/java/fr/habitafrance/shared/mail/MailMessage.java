package fr.habitafrance.shared.mail;

import fr.habitafrance.shared.model.Email;

/** E-mail pronto para enviar: HTML + alternativa em texto. */
public record MailMessage(Email to, String subject, String html, String text) {}
