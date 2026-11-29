package fr.habitafrance.auth.model;

import fr.habitafrance.shared.model.Email;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;

/**
 * Usuário de app_auth.users visto pelo backend. {@code passwordHash} só existe para verificação.
 */
public record AuthUser(
    UserId id,
    Email email,
    Optional<PasswordHash> passwordHash,
    Optional<Instant> bannedUntil,
    Optional<Instant> lockedUntil,
    Optional<Instant> deletedAt,
    boolean needsCompletion,
    Optional<Instant> emailConfirmedAt,
    Map<String, String> displayMeta,
    Optional<Instant> createdAt,
    Optional<Instant> updatedAt,
    Optional<Instant> lastSignInAt) {

  public AuthUser {
    displayMeta = Map.copyOf(displayMeta);
  }

  public boolean isDeleted() {
    return deletedAt.isPresent();
  }

  public boolean isBanned(Instant agora) {
    return bannedUntil.filter(t -> t.isAfter(agora)).isPresent();
  }

  public boolean isLocked(Instant agora) {
    return lockedUntil.filter(t -> t.isAfter(agora)).isPresent();
  }

  /** Pode abrir sessão? (nem apagado, nem banido, nem bloqueado por tentativas). */
  public boolean canLogIn(Instant agora) {
    return !isDeleted() && !isBanned(agora) && !isLocked(agora);
  }
}
