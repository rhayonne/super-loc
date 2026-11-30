package fr.habitafrance.audit.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** {@code log-connection}: registra a conexão de quem acabou de entrar. */
public interface ConnectionLogService {
  void record(AuthenticatedPrincipal who, Optional<String> timezone, ClientContext ctx);
}
