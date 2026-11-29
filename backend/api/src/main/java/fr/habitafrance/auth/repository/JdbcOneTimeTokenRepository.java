package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.OttRedemption;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import java.util.Optional;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcOneTimeTokenRepository implements OneTimeTokenRepository {
  private final JdbcClient jdbc;

  public JdbcOneTimeTokenRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public void issue(
      UserId user,
      TokenKind kind,
      TokenDigest digest,
      long ttlSeconds,
      Optional<UserId> createdBy,
      Optional<String> redirectTo) {
    jdbc.sql("select app_auth.ott_issue(:u, :kind, :hash, :ttl, cast(:by as uuid), :redirect)")
        .param("u", user.value())
        .param("kind", kind.code())
        .param("hash", digest.bytes())
        .param("ttl", (int) ttlSeconds)
        .param("by", createdBy.map(UserId::value).map(UUID::toString).orElse(null))
        .param("redirect", redirectTo.orElse(null))
        .query()
        .listOfRows();
  }

  @Override
  public Optional<OttRedemption> redeem(TokenDigest digest, Optional<TokenKind> kind) {
    return jdbc.sql("select * from app_auth.ott_redeem(:hash, cast(:kind as text))")
        .param("hash", digest.bytes())
        .param("kind", kind.map(TokenKind::code).orElse(null))
        .query(
            (rs, n) ->
                new OttRedemption(
                    new UserId(rs.getObject("o_user_id", UUID.class)),
                    TokenKind.fromCode(rs.getString("o_kind")).orElseThrow(),
                    rs.getBoolean("o_needs_completion")))
        .optional();
  }
}
