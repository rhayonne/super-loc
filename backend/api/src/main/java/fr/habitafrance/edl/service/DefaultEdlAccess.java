package fr.habitafrance.edl.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.repository.EdlRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import org.springframework.stereotype.Service;

@Service
public class DefaultEdlAccess implements EdlAccess {
  private final EdlRepository edls;

  public DefaultEdlAccess(EdlRepository edls) {
    this.edls = edls;
  }

  @Override
  public EdlContext visibleContext(UserId caller, long edlId) {
    if (!edls.isVisibleTo(caller, edlId)) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Accès refusé à cet état des lieux.");
    }
    return edls.context(edlId)
        .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "EDL introuvable."));
  }

  @Override
  public boolean isPreneur(long edlId, UserId user) {
    return edls.isPreneur(edlId, user);
  }

  @Override
  public long contractCountOf(UserId tenant) {
    return edls.contractCountOf(tenant);
  }
}
