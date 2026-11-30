package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccountCommands;
import fr.habitafrance.compte.model.AdminAction;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;
import org.springframework.stereotype.Service;

@Service
public class DefaultAccountAdminService implements AccountAdminService {
  private final CallerResolver callers;
  private final ProfilRepository profils;
  private final AccountAdminPolicy policy;
  private final AccountCommands commands;

  public DefaultAccountAdminService(
      CallerResolver callers,
      ProfilRepository profils,
      AccountAdminPolicy policy,
      AccountCommands commands) {
    this.callers = callers;
    this.profils = profils;
    this.policy = policy;
    this.commands = commands;
  }

  @Override
  public void manage(
      AuthenticatedPrincipal who,
      UserId target,
      AdminAction action,
      Optional<ClearPassword> newPassword,
      ClientContext ctx) {
    Appelant caller = callers.resolve(who);
    policy.authorize(caller, target, profils.find(target));
    switch (action) {
      case BAN -> commands.ban(target, caller.id(), ctx);
      case UNBAN -> commands.unban(target, caller.id(), ctx);
      case SET_PASSWORD ->
          commands.setPassword(
              target,
              newPassword.orElseThrow(
                  () ->
                      new ApiException(
                          ErrorCode.BAD_REQUEST,
                          "Mot de passe trop court (8 caractères minimum)",
                          400)),
              caller.id(),
              ctx);
    }
  }
}
