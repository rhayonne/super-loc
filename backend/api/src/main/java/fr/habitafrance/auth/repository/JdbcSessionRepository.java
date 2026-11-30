package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.RefreshOutcome;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionInfo;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.model.UserNotAllowedException;
import java.time.OffsetDateTime;
import java.util.Optional;
import java.util.UUID;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

/** Sessões/refresh via funções de app_auth; cada chamada comita sozinha (§ 16.1). */
@Repository
public class JdbcSessionRepository implements SessionRepository {
  private final JdbcClient jdbc;

  public JdbcSessionRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public SessionId create(
      UserId user, SessionOrigin origin, long ttlSeconds, TokenDigest refresh, ClientContext ctx) {
    try {
      UUID id =
          jdbc.sql(
                  "select app_auth.session_create(:user, :origin, :ttl, :hash, :ua, cast(:ip as inet))")
              .param("user", user.value())
              .param("origin", origin.code())
              .param("ttl", (int) ttlSeconds)
              .param("hash", refresh.bytes())
              .param("ua", ctx.userAgent())
              .param("ip", IpText.valid(ctx.ip()))
              .query(UUID.class)
              .single();
      return new SessionId(id);
    } catch (DataAccessException e) {
      if ("42501".equals(DbErrors.sqlState(e))) {
        throw new UserNotAllowedException();
      }
      throw e;
    }
  }

  @Override
  public RefreshOutcome rotate(TokenDigest old, TokenDigest next, int reuseSeconds) {
    return jdbc.sql("select * from app_auth.refresh_rotate(:old, :next, :reuse)")
        .param("old", old.bytes())
        .param("next", next.bytes())
        .param("reuse", reuseSeconds)
        .query(
            (rs, n) ->
                new RefreshOutcome(
                    RefreshOutcome.Status.valueOf(
                        rs.getString("o_status").toUpperCase(java.util.Locale.ROOT)),
                    Optional.ofNullable(rs.getObject("o_session_id", UUID.class))
                        .map(SessionId::new),
                    Optional.ofNullable(rs.getObject("o_user_id", UUID.class)).map(UserId::new),
                    Optional.ofNullable(rs.getString("o_origin")).flatMap(SessionOrigin::fromCode)))
        .single();
  }

  @Override
  public Optional<SessionInfo> info(SessionId session) {
    return jdbc.sql("select * from app_auth.session_info(:s)")
        .param("s", session.value())
        .query(
            (rs, n) ->
                new SessionInfo(
                    new UserId(rs.getObject("o_user_id", UUID.class)),
                    SessionOrigin.fromCode(rs.getString("o_origin")).orElse(SessionOrigin.PASSWORD),
                    rs.getObject("o_created_at", OffsetDateTime.class).toInstant(),
                    rs.getObject("o_not_after", OffsetDateTime.class).toInstant(),
                    rs.getBoolean("o_valid")))
        .optional();
  }

  @Override
  public boolean isValid(SessionId session, UserId user) {
    return Boolean.TRUE.equals(
        jdbc.sql("select app_auth.session_valid(:s, :u)")
            .param("s", session.value())
            .param("u", user.value())
            .query(Boolean.class)
            .single());
  }

  @Override
  public boolean isValidForSetup(SessionId session, UserId user) {
    return Boolean.TRUE.equals(
        jdbc.sql("select app_auth.session_valid_setup(:s, :u)")
            .param("s", session.value())
            .param("u", user.value())
            .query(Boolean.class)
            .single());
  }

  @Override
  public int revoke(UserId user, Optional<SessionId> session, RevokeScope scope, String reason) {
    return jdbc.sql("select app_auth.revoke_sessions(:u, cast(:s as uuid), :scope, :reason)")
        .param("u", user.value())
        .param("s", session.map(SessionId::value).map(UUID::toString).orElse(null))
        .param("scope", scope.code())
        .param("reason", reason)
        .query(Integer.class)
        .single();
  }
}
