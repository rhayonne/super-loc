package fr.habitafrance.audit.service;

import fr.habitafrance.audit.model.SignatureFingerprint;
import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.audit.repository.SignatureAuditRepository;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.stereotype.Service;

@Service
public class DefaultSignatureAuditService implements SignatureAuditService {
  private final CallerResolver callers;
  private final EdlAccess edls;
  private final SignerRoleResolver roles;
  private final SignatureAuditRepository audit;

  public DefaultSignatureAuditService(
      CallerResolver callers,
      EdlAccess edls,
      SignerRoleResolver roles,
      SignatureAuditRepository audit) {
    this.callers = callers;
    this.edls = edls;
    this.roles = roles;
    this.audit = audit;
  }

  @Override
  public String record(
      AuthenticatedPrincipal who,
      long edlId,
      String documentType,
      SignerRole claimedRole,
      ClientContext ctx) {
    Appelant caller = callers.resolve(who);
    // a RLS decide se o chamador VÊ o EDL (faisceau d'indices légitime)
    EdlContext edl = edls.visibleContext(caller.id(), edlId);
    SignerRole real =
        roles
            .resolve(caller, edl, edls.isPreneur(edlId, caller.id()))
            .orElseThrow(
                () ->
                    new ApiException(
                        ErrorCode.FORBIDDEN, "Vous n'êtes pas signataire de cet état des lieux."));
    if (real != claimedRole) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Rôle incohérent avec cet état des lieux.");
    }
    String hash = SignatureFingerprint.of(documentType, edl);
    audit.write(
        edl.id(), documentType, real, caller.id(), caller.email(), hash, ctx.ip(), ctx.userAgent());
    return hash;
  }
}
