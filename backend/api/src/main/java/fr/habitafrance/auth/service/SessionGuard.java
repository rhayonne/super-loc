package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.stereotype.Component;

/**
 * O JWT sozinho não basta: sessão revogada, usuário banido ou apagado têm de valer NA HORA (o hook
 * do PostgREST só cobre o PostgREST). Esta é a mesma checagem para as rotas do backend.
 */
@Component
public class SessionGuard {
  private final SessionRepository sessions;

  public SessionGuard(SessionRepository sessions) {
    this.sessions = sessions;
  }

  public void requireValid(AuthenticatedPrincipal who) {
    if (!sessions.isValid(new SessionId(who.sessionId()), new UserId(who.userId()))) {
      throw new ApiException(ErrorCode.SESSION_NOT_FOUND);
    }
  }
}
