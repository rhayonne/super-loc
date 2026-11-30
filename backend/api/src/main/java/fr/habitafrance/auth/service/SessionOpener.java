package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.config.ProtectionProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedAccess;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.repository.SessionRepository;
import org.springframework.stereotype.Component;

/** Abre sessões (login, signup, redeem) e remonta a resposta após uma rotação de refresh. */
@Component
public class SessionOpener {
  private final SessionRepository sessions;
  private final TokenGenerator tokens;
  private final AccessTokenIssuer issuer;
  private final long sessionTtlSeconds;
  private final long setupSessionTtlSeconds;

  public SessionOpener(
      SessionRepository sessions,
      TokenGenerator tokens,
      AccessTokenIssuer issuer,
      AuthProperties props,
      ProtectionProperties protection) {
    this.sessions = sessions;
    this.tokens = tokens;
    this.issuer = issuer;
    this.sessionTtlSeconds = props.refreshTtlSeconds();
    this.setupSessionTtlSeconds = protection.setupSessionTtlSeconds();
  }

  /**
   * Vida ABSOLUTA da sessão = refresh TTL (30 d), não a validade do access token. A sessão LIMITADA
   * do link de confirmação (só define a primeira senha) vive pouco: 30 min.
   */
  public IssuedSession open(AuthUser user, SessionOrigin origin, ClientContext ctx) {
    RefreshToken refresh = tokens.newRefreshToken();
    long ttl = origin.isSetupOnly() ? setupSessionTtlSeconds : sessionTtlSeconds;
    SessionId sid = sessions.create(user.id(), origin, ttl, refresh.digest(), ctx);
    return assemble(user, sid, origin, refresh);
  }

  public IssuedSession continueSession(
      AuthUser user, SessionId sid, SessionOrigin origin, RefreshToken refresh) {
    return assemble(user, sid, origin, refresh);
  }

  private IssuedSession assemble(
      AuthUser user, SessionId sid, SessionOrigin origin, RefreshToken refresh) {
    IssuedAccess access = issuer.issue(user.id(), sid, user.email());
    return new IssuedSession(
        sid, access.token(), access.expiresIn(), access.expiresAt(), refresh, user, origin);
  }
}
