package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

@Service
public class DefaultLogoutService implements LogoutService {
  private final SessionRepository sessions;
  private final AuditTrail audit;

  public DefaultLogoutService(SessionRepository sessions, AuditTrail audit) {
    this.sessions = sessions;
    this.audit = audit;
  }

  @Override
  public void logout(AuthenticatedPrincipal who, RevokeScope scope, ClientContext ctx) {
    UserId user = new UserId(who.userId());
    int revogadas =
        sessions.revoke(user, Optional.of(new SessionId(who.sessionId())), scope, "logout");
    if (revogadas > 0) {
      audit.record("logout", Optional.of(user), ctx, Map.of("scope", scope.code()));
    }
  }
}
