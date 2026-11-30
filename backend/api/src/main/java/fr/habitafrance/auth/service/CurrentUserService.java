package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ProfileUpdate;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** GET e PUT /user. */
public interface CurrentUserService {
  /** Usuário de uma sessão NORMAL (a limitada do link de confirmação é recusada). */
  AuthUser current(AuthenticatedPrincipal who);

  /** GET /user: também para a sessão limitada (o app lê o usuário antes de pedir a senha). */
  AuthUser currentOrSetup(AuthenticatedPrincipal who);

  /**
   * Só {@code data} de exibição; senha e e-mail são recusados (a troca real é /password/change).
   */
  AuthUser update(AuthenticatedPrincipal who, ProfileUpdate update);
}
