package fr.habitafrance.audit.repository;

import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.auth.model.UserId;

/** Journal de provas de assinatura ({@code signature_audit}): só INSERT, por função de serviço. */
public interface SignatureAuditRepository {
  void write(
      long edlId,
      String documentType,
      SignerRole role,
      UserId signer,
      String signerEmail,
      String documentHash,
      String ip,
      String userAgent);
}
