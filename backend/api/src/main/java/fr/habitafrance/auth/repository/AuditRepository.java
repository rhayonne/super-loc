package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import java.util.Map;
import java.util.Optional;

/** audit_write: {@code details} NUNCA com token, hash, senha ou link. */
public interface AuditRepository {
  void write(
      String event,
      Optional<UserId> user,
      Optional<UserId> actor,
      ClientContext ctx,
      Map<String, String> details);
}
