package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.PasswordRules;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionInfo;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Clock;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/**
 * Troca de senha. Exige a senha atual, EXCETO numa sessão recém-aberta por link de e-mail (convite
 * ou recovery, até 15 min). Só uma sessão de CONVITE zera {@code needs_completion}. Revoga as
 * outras sessões.
 */
@Service
public class DefaultPasswordChangeService implements PasswordChangeService {
  private static final Duration JANELA_LINK = Duration.ofMinutes(15);

  private final SessionGuard guard;
  private final SessionRepository sessions;
  private final UserRepository users;
  private final PasswordHasher hasher;
  private final AuditTrail audit;
  private final LoginDelay delay;
  private final Clock clock;

  public DefaultPasswordChangeService(
      SessionGuard guard,
      SessionRepository sessions,
      UserRepository users,
      PasswordHasher hasher,
      AuditTrail audit,
      LoginDelay delay,
      Clock clock) {
    this.guard = guard;
    this.sessions = sessions;
    this.users = users;
    this.hasher = hasher;
    this.audit = audit;
    this.delay = delay;
    this.clock = clock;
  }

  @Override
  public AuthUser change(
      AuthenticatedPrincipal who,
      Optional<ClearPassword> current,
      ClearPassword next,
      ClientContext ctx) {
    List<String> motivos = PasswordRules.violations(next);
    if (!motivos.isEmpty()) {
      throw new ApiException(
          ErrorCode.WEAK_PASSWORD, Map.of("weak_password", Map.of("reasons", motivos)));
    }
    guard.requireValid(who);
    SessionId sid = new SessionId(who.sessionId());
    UserId uid = new UserId(who.userId());
    SessionInfo info =
        sessions.info(sid).orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));
    AuthUser user =
        users.findById(uid).orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));

    if (!dispensaSenhaAtual(info)) {
      confereSenhaAtual(user, current, ctx);
    }
    if (user.passwordHash().isPresent() && hasher.matches(next, user.passwordHash().get())) {
      throw new ApiException(ErrorCode.SAME_PASSWORD);
    }
    users.setPassword(
        uid, hasher.hash(next), Optional.of(sid), info.origin() == SessionOrigin.INVITE);
    audit.record("password_change", Optional.of(uid), ctx, Map.of());
    return users.findById(uid).orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));
  }

  private boolean dispensaSenhaAtual(SessionInfo info) {
    return info.origin().isFromEmailLink()
        && info.createdAt().plus(JANELA_LINK).isAfter(clock.instant());
  }

  private void confereSenhaAtual(
      AuthUser user, Optional<ClearPassword> current, ClientContext ctx) {
    ClearPassword senha =
        current.orElseThrow(() -> new ApiException(ErrorCode.REAUTHENTICATION_NEEDED));
    String account = user.email().value();
    // mesmo atraso do login: uma sessão roubada não vira oráculo de força bruta da senha atual
    delay.require(ctx.ip(), account);
    boolean ok =
        user.canLogIn(clock.instant())
            && user.passwordHash().isPresent()
            && hasher.matches(senha, user.passwordHash().get());
    if (!ok) {
      delay.failure(ctx.ip(), account);
      audit.record("password_change_fail", Optional.of(user.id()), ctx, Map.of());
      throw new ApiException(ErrorCode.INVALID_CREDENTIALS);
    }
    delay.success(ctx.ip(), account);
  }
}
