package fr.habitafrance.temps_reel.repository;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.Properties;

/**
 * Conexão própria, com {@code ApplicationName} fixo (o operador a encontra em pg_stat_activity),
 * keep-alive de TCP e timeouts: uma conexão meio-aberta é detectada pelo {@code select 1}
 * periódico.
 */
public final class JdbcListenConnectionFactory implements ListenConnectionFactory {
  private final String url;
  private final String user;
  private final String password;
  private final String applicationName;

  public JdbcListenConnectionFactory(
      String url, String user, String password, String applicationName) {
    this.url = url;
    this.user = user;
    this.password = password;
    this.applicationName = applicationName;
  }

  @Override
  public Connection open() throws SQLException {
    Properties p = new Properties();
    p.setProperty("user", user);
    p.setProperty("password", password == null ? "" : password);
    p.setProperty("ApplicationName", applicationName);
    p.setProperty("tcpKeepAlive", "true");
    p.setProperty("connectTimeout", "5");
    p.setProperty("socketTimeout", "20");
    return DriverManager.getConnection(url, p);
  }
}
