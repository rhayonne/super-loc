package fr.habitafrance.audit.repository;

import fr.habitafrance.auth.model.UserId;

/** Journal de conexões ({@code connection_logs}) via {@code app_fn.connection_log_write}. */
public interface ConnectionLogRepository {
  void write(
      UserId user,
      String email,
      String ip,
      String userAgent,
      String device,
      String browser,
      String timezone);
}
