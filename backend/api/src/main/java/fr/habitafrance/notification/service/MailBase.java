package fr.habitafrance.notification.service;

import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.util.Optional;

/** Utilidades puras dos e-mails de notificação (sem estado). */
final class MailBase {
  private MailBase() {}

  /**
   * Base do app sem barra final (de {@code APP_URL}); só http(s), senão vazio (e-mail sem link).
   */
  static String appBase(String appUrl) {
    String raw = appUrl == null ? "" : appUrl.strip().replaceAll("/+$", "");
    return raw.matches("(?i)^https?://.+") ? raw : "";
  }

  /** Prénom = primeira palavra do nome completo. */
  static String firstName(String full) {
    String s = full == null ? "" : full.strip();
    int i = s.indexOf(' ');
    return i < 0 ? s : s.substring(0, i);
  }

  static Optional<Email> email(String raw) {
    try {
      return Optional.of(Email.of(raw));
    } catch (InvalidEmailException e) {
      return Optional.empty();
    }
  }
}
