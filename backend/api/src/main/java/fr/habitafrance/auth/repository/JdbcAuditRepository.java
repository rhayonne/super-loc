package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcAuditRepository implements AuditRepository {
  private final JdbcClient jdbc;

  public JdbcAuditRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public void write(
      String event,
      Optional<UserId> user,
      Optional<UserId> actor,
      ClientContext ctx,
      Map<String, String> details) {
    jdbc.sql(
            "select app_auth.audit_write(:event, cast(:u as uuid), cast(:a as uuid), cast(:ip as inet), :ua,"
                + " cast(:details as jsonb))")
        .param("event", event)
        .param("u", user.map(UserId::value).map(UUID::toString).orElse(null))
        .param("a", actor.map(UserId::value).map(UUID::toString).orElse(null))
        .param("ip", IpText.valid(ctx.ip()))
        .param("ua", ctx.userAgent())
        .param("details", JsonObject.of(details))
        .query()
        .listOfRows();
  }
}
