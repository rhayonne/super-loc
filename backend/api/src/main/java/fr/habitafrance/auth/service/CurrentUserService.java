package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ProfileUpdate;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** GET e PUT /user. */
public interface CurrentUserService {
  AuthUser current(AuthenticatedPrincipal who);

  /**
   * Só {@code data} de exibição; senha e e-mail são recusados (a troca real é /password/change).
   */
  AuthUser update(AuthenticatedPrincipal who, ProfileUpdate update);
}
