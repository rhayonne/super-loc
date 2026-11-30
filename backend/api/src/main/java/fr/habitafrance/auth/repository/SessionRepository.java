package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.RefreshOutcome;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionInfo;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/**
 * Sessões e refresh tokens. IMPORTANTE (§ 16.1 do contrato): cada chamada é UMA transação curta já
 * comitada; {@code rotate} que devolve REUSE já revogou a família, então nada pode dar rollback
 * depois.
 */
public interface SessionRepository {
  SessionId create(
      UserId user, SessionOrigin origin, long ttlSeconds, TokenDigest refresh, ClientContext ctx);

  RefreshOutcome rotate(TokenDigest old, TokenDigest next, int reuseSeconds);

  Optional<SessionInfo> info(SessionId session);

  /** Sessão NORMAL (a limitada, origin = confirmation, não vale). */
  boolean isValid(SessionId session, UserId user);

  /** Também a sessão limitada: só para GET /user e POST /password/set. */
  boolean isValidForSetup(SessionId session, UserId user);

  int revoke(UserId user, Optional<SessionId> session, RevokeScope scope, String reason);
}
