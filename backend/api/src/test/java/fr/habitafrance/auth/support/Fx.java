package fr.habitafrance.auth.support;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

/** Dados de teste compartilhados pelos testes de serviço. */
public final class Fx {
  public static final Instant AGORA = Instant.parse("2026-11-29T12:00:00Z");
  public static final Clock RELOGIO = Clock.fixed(AGORA, ZoneOffset.UTC);
  public static final ClientContext CTX = new ClientContext("203.0.113.7", "JUnit");
  public static final PasswordHash HASH =
      new PasswordHash("$argon2id$v=19$m=19456,t=4,p=1$c2Fs$aGFzaA");
  public static final AuthProperties PROPS =
      new AuthProperties(
          "s".repeat(64),
          900,
          30,
          10,
          1,
          300,
          86_400,
          new AuthProperties.Password(19456, 4, 1, 2, 2000));

  public static final fr.habitafrance.auth.config.ProtectionProperties PROTECTION =
      new fr.habitafrance.auth.config.ProtectionProperties(1800, 20, 3, 86_400);

  private Fx() {}

  public static AuthUser user() {
    return user(UserId.of(UUID.randomUUID().toString()));
  }

  public static AuthUser user(UserId id) {
    return new AuthUser(
        id,
        Email.of("jean@example.fr"),
        Optional.of(HASH),
        Optional.empty(),
        Optional.empty(),
        Optional.empty(),
        false,
        Optional.of(AGORA),
        Map.of("full_name", "Jean Dupont"),
        Optional.of(AGORA),
        Optional.of(AGORA),
        Optional.empty());
  }

  public static AuthUser with(
      AuthUser u, Optional<Instant> banned, Optional<Instant> locked, Optional<Instant> deleted) {
    return new AuthUser(
        u.id(),
        u.email(),
        u.passwordHash(),
        banned,
        locked,
        deleted,
        u.needsCompletion(),
        u.emailConfirmedAt(),
        u.displayMeta(),
        u.createdAt(),
        u.updatedAt(),
        u.lastSignInAt());
  }

  public static AuthUser needingCompletion(AuthUser u) {
    return new AuthUser(
        u.id(),
        u.email(),
        u.passwordHash(),
        u.bannedUntil(),
        u.lockedUntil(),
        u.deletedAt(),
        true,
        u.emailConfirmedAt(),
        u.displayMeta(),
        u.createdAt(),
        u.updatedAt(),
        u.lastSignInAt());
  }
}
