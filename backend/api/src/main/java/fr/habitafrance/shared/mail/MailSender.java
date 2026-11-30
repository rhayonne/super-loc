package fr.habitafrance.shared.mail;

/** Porta de envio de e-mail. Nunca lança: devolve se foi entregue ao SMTP (ou aceito na fila). */
public interface MailSender {
  boolean send(MailMessage message);

  /** SMTP configurado? (diagnóstico do modo {@code test} do convite). */
  default boolean isConfigured() {
    return true;
  }
}
