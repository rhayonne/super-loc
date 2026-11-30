package fr.habitafrance.shared.repository;

import java.util.UUID;
import java.util.function.Function;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * {@code BEGIN READ ONLY; SET LOCAL ROLE authenticated; set_config('request.jwt.claims', ...,
 * true)}. Tudo é LOCAL à transação: ao terminar (commit ou rollback) o papel e os claims voltam ao
 * que eram e a conexão volta limpa ao pool — nenhum {@code SET} de sessão (vazaria para a próxima
 * requisição na mesma conexão). O papel {@code app_api} não tem DML; ele só pode TROCAR para {@code
 * authenticated} (associação sem herança, ver infra/docker/pg/post/20-app-fn.sql).
 */
@Repository
public class JdbcCallerRights implements CallerRights {
  private final TransactionTemplate tx;
  private final JdbcClient jdbc;

  public JdbcCallerRights(PlatformTransactionManager manager, JdbcClient jdbc) {
    this.tx = new TransactionTemplate(manager);
    this.tx.setReadOnly(true);
    this.jdbc = jdbc;
  }

  @Override
  public <T> T read(UUID userId, Function<JdbcClient, T> work) {
    String claims =
        "{\"sub\":\"" + userId + "\",\"role\":\"authenticated\",\"aud\":\"authenticated\"}";
    return tx.execute(
        status -> {
          jdbc.sql("select set_config('request.jwt.claims', :claims, true)")
              .param("claims", claims)
              .query()
              .listOfRows();
          jdbc.sql("set local role authenticated").update();
          return work.apply(jdbc);
        });
  }
}
