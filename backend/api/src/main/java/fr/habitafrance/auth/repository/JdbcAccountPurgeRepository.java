package fr.habitafrance.auth.repository;

import java.time.Duration;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcAccountPurgeRepository implements AccountPurgeRepository {
  private final JdbcClient jdbc;

  public JdbcAccountPurgeRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public int purgeUnconfirmed(Duration olderThan, int limit) {
    try {
      return jdbc.sql("select app_fn.purge_unconfirmed_accounts(make_interval(secs => :s), :l)")
          .param("s", (double) olderThan.toSeconds())
          .param("l", limit)
          .query(Integer.class)
          .single();
    } catch (DataAccessException e) {
      if ("22023".equals(DbErrors.sqlState(e))) {
        throw new IllegalArgumentException("janela de purga abaixo do mínimo do banco");
      }
      throw e;
    }
  }
}
