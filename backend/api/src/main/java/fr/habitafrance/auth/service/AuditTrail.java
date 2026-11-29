package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.AuditRepository;
import java.util.Map;
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

/** Trilha de auditoria "melhor esforço": uma falha ao gravar NUNCA derruba o login. */
@Component
public class AuditTrail {
  private static final Logger LOG = LoggerFactory.getLogger(AuditTrail.class);
  private final AuditRepository repository;

  public AuditTrail(AuditRepository repository) {
    this.repository = repository;
  }

  /** {@code details} sem token, hash, senha, link ou e-mail. */
  public void record(
      String event, Optional<UserId> user, ClientContext ctx, Map<String, String> details) {
    try {
      repository.write(event, user, Optional.empty(), ctx, details);
    } catch (RuntimeException e) {
      LOG.warn("falha ao gravar auditoria '{}' ({})", event, e.getClass().getSimpleName());
    }
  }
}
