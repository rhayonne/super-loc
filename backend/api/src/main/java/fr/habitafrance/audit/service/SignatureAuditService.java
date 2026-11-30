package fr.habitafrance.audit.service;

import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** {@code record-signature-audit}: prova de assinatura de um EDL/bail (papel deduzido do EDL). */
public interface SignatureAuditService {
  /**
   * @return a impressão digital (SHA-256 hex) gravada.
   */
  String record(
      AuthenticatedPrincipal who,
      long edlId,
      String documentType,
      SignerRole claimedRole,
      ClientContext ctx);
}
