package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.OttRedemption;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/** Tokens de uso único (hash em banco). */
public interface OneTimeTokenRepository {
  /** ott_issue: invalida o anterior do mesmo (usuário, tipo). */
  void issue(
      UserId user,
      TokenKind kind,
      TokenDigest digest,
      long ttlSeconds,
      Optional<UserId> createdBy,
      Optional<String> redirectTo);

  /**
   * ott_redeem: UMA instrução atômica; vazio = recusado (reuso, expirado, substituído, tipo
   * errado).
   */
  Optional<OttRedemption> redeem(TokenDigest digest, Optional<TokenKind> kind);
}
