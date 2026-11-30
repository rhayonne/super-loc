package fr.habitafrance.shared.repository;

import java.util.UUID;
import java.util.function.Function;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Executa LEITURAS com os direitos de um usuário: a RLS do Postgres decide (mesma mecânica do
 * PostgREST). Nunca escreve: a transação é READ ONLY.
 */
public interface CallerRights {
  <T> T read(UUID userId, Function<JdbcClient, T> work);
}
