package fr.habitafrance.auth.repository;

import java.sql.SQLException;

/**
 * Extrai o SQLSTATE/constraint de uma falha do banco SEM nunca expor a mensagem (traz dado
 * pessoal).
 */
final class DbErrors {
  private DbErrors() {}

  static String sqlState(Throwable t) {
    for (Throwable c = t; c != null; c = c.getCause()) {
      if (c instanceof SQLException e && e.getSQLState() != null) {
        return e.getSQLState();
      }
    }
    return "";
  }

  /** Nome da constraint violada (pgjdbc), ou "" se indisponível. */
  static String constraint(Throwable t) {
    for (Throwable c = t; c != null; c = c.getCause()) {
      if (c instanceof org.postgresql.util.PSQLException e && e.getServerErrorMessage() != null) {
        String n = e.getServerErrorMessage().getConstraint();
        return n == null ? "" : n;
      }
    }
    return "";
  }
}
