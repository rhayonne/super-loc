package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.PasswordRules;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.model.UserNotFoundException;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

@Service
public class DefaultAccountCommands implements AccountCommands {
  /** Equivalente ao {@code ban_duration = 876600h} das edge functions (≈ 100 anos). */
  static final Duration BAN = Duration.ofHours(876_600);

  private final UserRepository users;
  private final PasswordHasher hasher;
  private final AuditTrail audit;
  private final Clock clock;

  public DefaultAccountCommands(
      UserRepository users, PasswordHasher hasher, AuditTrail audit, Clock clock) {
    this.users = users;
    this.hasher = hasher;
    this.audit = audit;
    this.clock = clock;
  }

  @Override
  public void ban(UserId target, UserId actor, ClientContext ctx) {
    run(() -> users.ban(target, Optional.of(clock.instant().plus(BAN))));
    audit.record("admin_ban", Optional.of(target), ctx, Map.of("by", actor.toString()));
  }

  @Override
  public void unban(UserId target, UserId actor, ClientContext ctx) {
    run(() -> users.ban(target, Optional.empty()));
    audit.record("admin_unban", Optional.of(target), ctx, Map.of("by", actor.toString()));
  }

  @Override
  public void setPassword(UserId target, ClearPassword password, UserId actor, ClientContext ctx) {
    if (!PasswordRules.violations(password).isEmpty()) {
      throw new ApiException(
          ErrorCode.BAD_REQUEST, "Mot de passe trop court (8 caractères minimum)", 400);
    }
    run(() -> users.setPassword(target, hasher.hash(password), Optional.empty(), false));
    audit.record("admin_password_set", Optional.of(target), ctx, Map.of("by", actor.toString()));
  }

  @Override
  public void delete(UserId target, UserId actor, ClientContext ctx) {
    if (!users.delete(target)) {
      throw new ApiException(ErrorCode.NOT_FOUND, "Utilisateur introuvable.");
    }
    audit.record("admin_delete", Optional.empty(), ctx, Map.of("by", actor.toString()));
  }

  private static void run(Runnable action) {
    try {
      action.run();
    } catch (UserNotFoundException e) {
      throw new ApiException(ErrorCode.NOT_FOUND, "Utilisateur introuvable.");
    }
  }
}
