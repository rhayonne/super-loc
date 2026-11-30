package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** {@code delete-account}: o usuário apaga a PRÓPRIA conta (se não tiver contrato). */
public interface AccountDeletionService {
  void deleteOwnAccount(AuthenticatedPrincipal who, ClientContext ctx);
}
