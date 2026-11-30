package fr.habitafrance.notification.model;

import java.util.Optional;

/** Resultado de uma notificação (o controller o mapeia para o JSON das edge functions). */
public record NotifyResult(
    boolean sent,
    Optional<String> recipient,
    Optional<String> smtpError,
    Optional<String> skipped,
    Optional<String> reason) {

  /** Nunca o texto cru do SMTP (traz endereços/host): mensagem fixa. */
  public static final String SMTP_FAILURE = "L'e-mail n'a pas pu être envoyé.";

  public static NotifyResult delivered(boolean ok) {
    return new NotifyResult(
        ok,
        Optional.empty(),
        ok ? Optional.empty() : Optional.of(SMTP_FAILURE),
        Optional.empty(),
        Optional.empty());
  }

  public NotifyResult toRecipient(String address) {
    return new NotifyResult(sent, Optional.of(address), smtpError, skipped, reason);
  }

  public static NotifyResult failed(String smtpError) {
    return new NotifyResult(
        false, Optional.empty(), Optional.of(smtpError), Optional.empty(), Optional.empty());
  }

  public static NotifyResult skipped(String why) {
    return new NotifyResult(
        false, Optional.empty(), Optional.empty(), Optional.of(why), Optional.empty());
  }

  public static NotifyResult reason(String code) {
    return new NotifyResult(
        false, Optional.empty(), Optional.empty(), Optional.empty(), Optional.of(code));
  }
}
