package fr.habitafrance.notification.repository;

import java.util.Optional;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcPlatformSettingsRepository implements PlatformSettingsRepository {
  private final JdbcClient jdbc;

  public JdbcPlatformSettingsRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public Optional<String> newAccountsEmail() {
    return column("o_new_accounts");
  }

  @Override
  public Optional<String> supportEmail() {
    return column("o_support");
  }

  @Override
  public Optional<String> superAdminEmail() {
    return jdbc.sql("select app_fn.super_admin_email()")
        .query(String.class)
        .optional()
        .map(String::strip)
        .filter(s -> !s.isEmpty());
  }

  private Optional<String> column(String name) {
    return jdbc.sql("select " + name + " from app_fn.platform_emails()")
        .query(String.class)
        .optional()
        .map(String::strip)
        .filter(s -> !s.isEmpty());
  }
}
