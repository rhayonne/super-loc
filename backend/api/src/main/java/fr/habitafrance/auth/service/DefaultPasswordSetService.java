package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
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
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/**
 * A regra « uma única vez, só com a sessão limitada, só se a conta não tem senha » mora no BANCO
 * (um UPDATE atômico com {@code where password_hash is null}); aqui só a ordem das checagens
 * baratas antes do hash caro. Sem {@code @Transactional}: cada chamada de repositório já comita (§
 * 16.1).
 */
@Service
public class DefaultPasswordSetService implements PasswordSetService {
  private final SessionGuard guard;
  private final SessionRepository sessions;
  private final UserRepository users;
  private final PasswordHasher hasher;
  private final SessionOpener opener;
  private final AuditTrail audit;

  public DefaultPasswordSetService(
      SessionGuard guard,
      SessionRepository sessions,
      UserRepository users,
      PasswordHasher hasher,
      SessionOpener opener,
      AuditTrail audit) {
    this.guard = guard;
    this.sessions = sessions;
    this.users = users;
    this.hasher = hasher;
    this.opener = opener;
    this.audit = audit;
  }

  @Override
  public IssuedSession set(AuthenticatedPrincipal who, ClearPassword password, ClientContext ctx) {
    List<String> motivos = PasswordRules.violations(password);
    if (!motivos.isEmpty()) {
      throw new ApiException(
          ErrorCode.WEAK_PASSWORD, Map.of("weak_password", Map.of("reasons", motivos)));
    }
    guard.requireValidForSetup(who);
    SessionId sid = new SessionId(who.sessionId());
    UserId uid = new UserId(who.userId());
    SessionInfo info =
        sessions.info(sid).orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));
    if (info.origin() != SessionOrigin.CONFIRMATION) {
      throw new ApiException(
          ErrorCode.FORBIDDEN); // sessão normal: a senha só muda por /password/change
    }
    if (!users.setFirstPassword(uid, sid, hasher.hash(password))) {
      audit.record("password_first_set_denied", Optional.of(uid), ctx, Map.of());
      throw new ApiException(ErrorCode.FORBIDDEN);
    }
    AuthUser user =
        users.findById(uid).orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));
    IssuedSession nova = opener.open(user, SessionOrigin.PASSWORD, ctx);
    audit.record("password_first_set", Optional.of(uid), ctx, Map.of());
    return nova;
  }
}
