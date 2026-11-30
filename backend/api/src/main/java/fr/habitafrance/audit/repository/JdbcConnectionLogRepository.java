package fr.habitafrance.audit.repository;

import fr.habitafrance.auth.model.UserId;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcConnectionLogRepository implements ConnectionLogRepository {
  private final JdbcClient jdbc;

  public JdbcConnectionLogRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public void write(
      UserId user,
      String email,
      String ip,
      String userAgent,
      String device,
      String browser,
      String timezone) {
    jdbc.sql("select app_fn.connection_log_write(:u, :e, :ip, :ua, :d, :b, :tz)")
        .param("u", user.value())
        .param("e", email)
        .param("ip", ip)
        .param("ua", userAgent)
        .param("d", device)
        .param("b", browser)
        .param("tz", timezone)
        .query()
        .listOfRows();
  }
}
