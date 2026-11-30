package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.service.CurrentUserService;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.stereotype.Service;

@Service
public class DefaultCallerResolver implements CallerResolver {
  private final CurrentUserService users;
  private final ProfilRepository profils;

  public DefaultCallerResolver(CurrentUserService users, ProfilRepository profils) {
    this.users = users;
    this.profils = profils;
  }

  @Override
  public Appelant resolve(AuthenticatedPrincipal who) {
    AuthUser user;
    try {
      user = users.current(who);
    } catch (ApiException e) {
      if (e.code() == ErrorCode.SESSION_NOT_FOUND) {
        // nas rotas /functions/v1 a sessão morta é « não autenticado » (como o getUser() das edge)
        throw new ApiException(ErrorCode.BAD_JWT, "Jeton invalide ou expiré.");
      }
      throw e;
    }
    return new Appelant(user.id(), user.email().value(), profils.find(user.id()));
  }
}
