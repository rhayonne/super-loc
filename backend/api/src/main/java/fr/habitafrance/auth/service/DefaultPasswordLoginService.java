package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.time.Clock;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/**
 * Login por senha. SEM {@code @Transactional}: {@code login_failed} é uma transação própria já
 * comitada ANTES de a exceção sair (senão o bloqueio de 5 falhas nunca dispararia: § 16.1).
 */
@Service
public class DefaultPasswordLoginService implements PasswordLoginService {
  private final UserRepository users;
  private final PasswordHasher hasher;
  private final SessionOpener opener;
  private final AuditTrail audit;
  private final AuthProperties props;
  private final Clock clock;

  public DefaultPasswordLoginService(
      UserRepository users,
      PasswordHasher hasher,
      SessionOpener opener,
      AuditTrail audit,
      AuthProperties props,
      Clock clock) {
    this.users = users;
    this.hasher = hasher;
    this.opener = opener;
    this.audit = audit;
    this.props = props;
    this.clock = clock;
  }

  @Override
  public IssuedSession login(String rawEmail, ClearPassword password, ClientContext ctx) {
    Optional<AuthUser> found = parse(rawEmail).flatMap(users::findForLogin);
    if (found.isEmpty()) {
      throw recusa(password, Optional.empty(), "unknown", ctx);
    }
    AuthUser user = found.get();
    if (!user.canLogIn(clock.instant()) || user.passwordHash().isEmpty()) {
      throw recusa(password, Optional.of(user), "blocked", ctx);
    }
    if (!hasher.matches(password, user.passwordHash().get())) {
      users.recordLoginFailure(user.id(), props.loginMaxAttempts(), props.loginLockSeconds());
      audit.record("login_fail", Optional.of(user.id()), ctx, Map.of("reason", "bad_password"));
      throw new ApiException(ErrorCode.INVALID_CREDENTIALS);
    }
    users.recordLoginSuccess(user.id());
    AuthUser full =
        users
            .findById(user.id())
            .orElseThrow(() -> new ApiException(ErrorCode.INVALID_CREDENTIALS));
    IssuedSession session = opener.open(full, SessionOrigin.PASSWORD, ctx);
    audit.record("login_ok", Optional.of(user.id()), ctx, Map.of());
    return session;
  }

  /** Gasta o tempo de uma verificação e devolve o MESMO erro (sem enumeração de contas). */
  private ApiException recusa(
      ClearPassword password, Optional<AuthUser> user, String motivo, ClientContext ctx) {
    hasher.burn(password);
    audit.record("login_fail", user.map(AuthUser::id), ctx, Map.of("reason", motivo));
    return new ApiException(ErrorCode.INVALID_CREDENTIALS);
  }

  private static Optional<Email> parse(String raw) {
    try {
      return Optional.of(Email.of(raw));
    } catch (InvalidEmailException e) {
      return Optional.empty();
    }
  }
}
