package fr.habitafrance.auth.service;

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
 * Login por senha. Contra força bruta: atraso progressivo por (IP + conta) ({@link LoginDelay}),
 * nunca o bloqueio da conta (um terceiro a travaria de propósito). Conta com e-mail NÃO confirmado
 * só é dita assim depois de a senha estar CERTA (quem erra a senha recebe o erro genérico de
 * sempre).
 */
@Service
public class DefaultPasswordLoginService implements PasswordLoginService {
  private final UserRepository users;
  private final PasswordHasher hasher;
  private final SessionOpener opener;
  private final AuditTrail audit;
  private final LoginDelay delay;
  private final Clock clock;

  public DefaultPasswordLoginService(
      UserRepository users,
      PasswordHasher hasher,
      SessionOpener opener,
      AuditTrail audit,
      LoginDelay delay,
      Clock clock) {
    this.users = users;
    this.hasher = hasher;
    this.opener = opener;
    this.audit = audit;
    this.delay = delay;
    this.clock = clock;
  }

  @Override
  public IssuedSession login(String rawEmail, ClearPassword password, ClientContext ctx) {
    String account = rawEmail == null ? "" : rawEmail.strip();
    delay.require(ctx.ip(), account); // 429 enquanto este (IP, conta) estiver esperando
    Optional<AuthUser> found = parse(rawEmail).flatMap(users::findForLogin);
    if (found.isEmpty()) {
      throw recusa(password, Optional.empty(), "unknown", account, ctx);
    }
    AuthUser user = found.get();
    if (!user.canLogIn(clock.instant()) || user.passwordHash().isEmpty()) {
      throw recusa(password, Optional.of(user), "blocked", account, ctx);
    }
    if (!hasher.matches(password, user.passwordHash().get())) {
      delay.failure(ctx.ip(), account);
      audit.record("login_fail", Optional.of(user.id()), ctx, Map.of("reason", "bad_password"));
      throw new ApiException(ErrorCode.INVALID_CREDENTIALS);
    }
    delay.success(ctx.ip(), account);
    if (user.emailConfirmedAt().isEmpty()) {
      audit.record("login_unconfirmed", Optional.of(user.id()), ctx, Map.of());
      throw new ApiException(ErrorCode.EMAIL_NOT_CONFIRMED);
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
      ClearPassword password,
      Optional<AuthUser> user,
      String motivo,
      String account,
      ClientContext ctx) {
    hasher.burn(password);
    delay.failure(ctx.ip(), account);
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
