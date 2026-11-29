package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** POST /password/change. */
public interface PasswordChangeService {
  AuthUser change(
      AuthenticatedPrincipal who,
      Optional<ClearPassword> current,
      ClearPassword next,
      ClientContext ctx);
}
