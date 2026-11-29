package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshOutcome;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.Map;
import org.springframework.stereotype.Service;

/**
 * Rotaciona o refresh token. SEM {@code @Transactional}: quando {@code refresh_rotate} devolve
 * REUSE a família JÁ foi revogada numa transação comitada; só então mapeamos o status para HTTP (§
 * 16.1).
 */
@Service
public class DefaultRefreshService implements RefreshService {
  private final SessionRepository sessions;
  private final UserRepository users;
  private final TokenGenerator tokens;
  private final SessionOpener opener;
  private final AuditTrail audit;
  private final int reuseSeconds;

  public DefaultRefreshService(
      SessionRepository sessions,
      UserRepository users,
      TokenGenerator tokens,
      SessionOpener opener,
      AuditTrail audit,
      AuthProperties props) {
    this.sessions = sessions;
    this.users = users;
    this.tokens = tokens;
    this.opener = opener;
    this.audit = audit;
    this.reuseSeconds = props.refreshReuseSeconds();
  }

  @Override
  public IssuedSession refresh(RefreshToken old, ClientContext ctx) {
    RefreshToken next = tokens.newRefreshToken();
    RefreshOutcome outcome = sessions.rotate(old.digest(), next.digest(), reuseSeconds);
    return switch (outcome.status()) {
      case INVALID -> throw new ApiException(ErrorCode.REFRESH_TOKEN_NOT_FOUND);
      case REUSE -> {
        audit.record("refresh_reuse_denied", outcome.userId(), ctx, Map.of());
        throw new ApiException(ErrorCode.REFRESH_TOKEN_ALREADY_USED);
      }
      case OK -> {
        AuthUser user =
            users
                .findById(outcome.userId().orElseThrow())
                .orElseThrow(() -> new ApiException(ErrorCode.REFRESH_TOKEN_NOT_FOUND));
        yield opener.continueSession(
            user, outcome.sessionId().orElseThrow(), outcome.origin().orElseThrow(), next);
      }
    };
  }
}
