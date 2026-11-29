package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** POST /logout?scope=. */
public interface LogoutService {
  /** Idempotente: sessão já morta não é erro (o cliente só quer sair). */
  void logout(AuthenticatedPrincipal who, RevokeScope scope, ClientContext ctx);
}
