package fr.habitafrance.audit.repository;

import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.auth.model.UserId;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcSignatureAuditRepository implements SignatureAuditRepository {
  private final JdbcClient jdbc;

  public JdbcSignatureAuditRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public void write(
      long edlId,
      String documentType,
      SignerRole role,
      UserId signer,
      String signerEmail,
      String documentHash,
      String ip,
      String userAgent) {
    jdbc.sql("select app_fn.signature_audit_write(:edl, :dt, :role, :s, :se, :h, :ip, :ua)")
        .param("edl", edlId)
        .param("dt", documentType)
        .param("role", role.code())
        .param("s", signer.value())
        .param("se", signerEmail)
        .param("h", documentHash)
        .param("ip", ip)
        .param("ua", userAgent)
        .query()
        .listOfRows();
  }
}
