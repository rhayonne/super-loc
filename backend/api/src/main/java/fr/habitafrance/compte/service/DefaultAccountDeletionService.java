package fr.habitafrance.compte.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.service.AccountCommands;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.stereotype.Service;

@Service
public class DefaultAccountDeletionService implements AccountDeletionService {
  private final CallerResolver callers;
  private final EdlAccess edls;
  private final AccountCommands commands;

  public DefaultAccountDeletionService(
      CallerResolver callers, EdlAccess edls, AccountCommands commands) {
    this.callers = callers;
    this.edls = edls;
    this.commands = commands;
  }

  @Override
  public void deleteOwnAccount(AuthenticatedPrincipal who, ClientContext ctx) {
    Appelant caller = callers.resolve(who);
    if (edls.contractCountOf(caller.id()) > 0) {
      throw new ApiException(
          ErrorCode.BAD_REQUEST,
          "Impossible de supprimer : ce compte est associé à des contrats existants.",
          400);
    }
    commands.delete(caller.id(), caller.id(), ctx);
  }
}
