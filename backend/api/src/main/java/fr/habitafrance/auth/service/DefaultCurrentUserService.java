package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ProfileUpdate;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.stereotype.Service;

@Service
public class DefaultCurrentUserService implements CurrentUserService {
  private final SessionGuard guard;
  private final UserRepository users;

  public DefaultCurrentUserService(SessionGuard guard, UserRepository users) {
    this.guard = guard;
    this.users = users;
  }

  @Override
  public AuthUser current(AuthenticatedPrincipal who) {
    guard.requireValid(who); // base de TODAS as rotas /functions/v1: a sessão limitada não passa
    return load(who);
  }

  @Override
  public AuthUser currentOrSetup(AuthenticatedPrincipal who) {
    guard.requireValidForSetup(who);
    return load(who);
  }

  private AuthUser load(AuthenticatedPrincipal who) {
    return users
        .findById(new UserId(who.userId()))
        .orElseThrow(() -> new ApiException(ErrorCode.SESSION_NOT_FOUND));
  }

  @Override
  public AuthUser update(AuthenticatedPrincipal who, ProfileUpdate update) {
    guard.requireValid(who);
    if (update.passwordRequested()) {
      throw new ApiException(ErrorCode.REAUTHENTICATION_NEEDED, 422);
    }
    if (update.emailRequested()) {
      throw new ApiException(ErrorCode.VALIDATION_FAILED, "Email change is not supported");
    }
    users.updateProfile(new UserId(who.userId()), update.data());
    return load(who);
  }
}
