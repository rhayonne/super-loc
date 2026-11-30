package fr.habitafrance.notification.controller;

import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.model.NotifyResult;
import java.util.Optional;

/** Modelo -> DTO (o DTO nunca depende do modelo). */
final class NotifyMapper {
  private NotifyMapper() {}

  static NotifyResponse response(NotifyResult r) {
    return new NotifyResponse(
        r.sent(),
        r.recipient().orElse(null),
        r.smtpError().orElse(null),
        r.skipped().orElse(null),
        r.reason().orElse(null));
  }

  static Optional<String> optional(String s) {
    return Optional.ofNullable(s).filter(v -> !v.isBlank());
  }
}
