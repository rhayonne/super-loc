package fr.habitafrance.auth.model;

import java.util.Optional;

/** Resultado de refresh_rotate: OK, INVALID ou REUSE (esta já tendo revogado a sessão inteira). */
public record RefreshOutcome(
    Status status,
    Optional<SessionId> sessionId,
    Optional<UserId> userId,
    Optional<SessionOrigin> origin) {

  public enum Status {
    OK,
    INVALID,
    REUSE
  }
}
