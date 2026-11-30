package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.AdminAction;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** {@code manage-user-auth}: ban, unban e senha definida por um administrador. */
public interface AccountAdminService {
  void manage(
      AuthenticatedPrincipal who,
      UserId target,
      AdminAction action,
      Optional<ClearPassword> newPassword,
      ClientContext ctx);
}
