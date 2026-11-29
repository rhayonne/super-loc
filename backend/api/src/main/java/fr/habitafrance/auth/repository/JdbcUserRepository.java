package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

/**
 * Acesso a app_auth.users SOMENTE por funções SECURITY DEFINER (o papel app_api não tem DML). Sem
 * {@code @Transactional}: cada chamada é uma transação curta já comitada (§ 16.1).
 */
@Repository
public class JdbcUserRepository implements UserRepository {
  private static final String PHONE_CONSTRAINT = "users_client_phone_unique_locataire";
  private final JdbcClient jdbc;

  public JdbcUserRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public UserId create(
      Email email, PasswordHash hash, Map<String, String> meta, boolean needsCompletion) {
    try {
      UUID id =
          jdbc.sql("select app_auth.create_user(:email, :hash, cast(:meta as jsonb), :needs, true)")
              .param("email", email.value())
              .param("hash", hash.value())
              .param("meta", JsonObject.of(meta))
              .param("needs", needsCompletion)
              .query(UUID.class)
              .single();
      return new UserId(id);
    } catch (DataAccessException e) {
      if ("23505".equals(DbErrors.sqlState(e))) {
        if (PHONE_CONSTRAINT.equals(DbErrors.constraint(e))) {
          throw new PhoneAlreadyUsedException();
        }
        throw new EmailAlreadyRegisteredException();
      }
      throw e;
    }
  }

  @Override
  public Optional<AuthUser> findForLogin(Email email) {
    return jdbc.sql("select * from app_auth.login_lookup(:email)")
        .param("email", email.value())
        .query(
            (rs, n) ->
                new AuthUser(
                    new UserId(rs.getObject("o_id", UUID.class)),
                    email,
                    Optional.ofNullable(rs.getString("o_password_hash")).map(PasswordHash::new),
                    instant(rs, "o_banned_until"),
                    instant(rs, "o_locked_until"),
                    instant(rs, "o_deleted_at"),
                    rs.getBoolean("o_needs_completion"),
                    instant(rs, "o_email_confirmed_at"),
                    Map.of(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty()))
        .optional();
  }

  @Override
  public Optional<AuthUser> findById(UserId id) {
    return jdbc.sql("select * from app_auth.user_lookup(:id)")
        .param("id", id.value())
        .query(
            (rs, n) ->
                new AuthUser(
                    new UserId(rs.getObject("o_id", UUID.class)),
                    Email.of(rs.getString("o_email")),
                    Optional.ofNullable(rs.getString("o_password_hash")).map(PasswordHash::new),
                    instant(rs, "o_banned_until"),
                    Optional.empty(),
                    instant(rs, "o_deleted_at"),
                    rs.getBoolean("o_needs_completion"),
                    instant(rs, "o_email_confirmed_at"),
                    DisplayMeta.parse(rs.getString("o_display_meta")),
                    instant(rs, "o_created_at"),
                    instant(rs, "o_updated_at"),
                    instant(rs, "o_last_sign_in_at")))
        .optional();
  }

  @Override
  public Optional<Instant> recordLoginFailure(UserId id, int maxAttempts, int lockSeconds) {
    OffsetDateTime locked =
        jdbc.sql("select app_auth.login_failed(:id, :max, :lock)")
            .param("id", id.value())
            .param("max", maxAttempts)
            .param("lock", lockSeconds)
            .query(OffsetDateTime.class)
            .optional()
            .orElse(null);
    return Optional.ofNullable(locked).map(OffsetDateTime::toInstant);
  }

  @Override
  public void recordLoginSuccess(UserId id) {
    jdbc.sql("select app_auth.login_ok(:id)").param("id", id.value()).query().listOfRows();
  }

  @Override
  public void setPassword(
      UserId id, PasswordHash hash, Optional<SessionId> keepSession, boolean clearNeeds) {
    jdbc.sql("select app_auth.password_set(:id, :hash, cast(:keep as uuid), :clear)")
        .param("id", id.value())
        .param("hash", hash.value())
        .param("keep", keepSession.map(SessionId::value).map(UUID::toString).orElse(null))
        .param("clear", clearNeeds)
        .query()
        .listOfRows();
  }

  @Override
  public void updateProfile(UserId id, Map<String, String> data) {
    jdbc.sql("select app_auth.profile_update(:id, cast(:data as jsonb))")
        .param("id", id.value())
        .param("data", JsonObject.of(data))
        .query()
        .listOfRows();
  }

  @Override
  public void ban(UserId id, Optional<Instant> until) {
    jdbc.sql("select app_auth.user_ban(:id, cast(:until as timestamptz))")
        .param("id", id.value())
        .param("until", until.map(OffsetDateTimes::utc).map(OffsetDateTime::toString).orElse(null))
        .query()
        .listOfRows();
  }

  @Override
  public boolean delete(UserId id) {
    return Boolean.TRUE.equals(
        jdbc.sql("select app_auth.user_delete(:id)")
            .param("id", id.value())
            .query(Boolean.class)
            .single());
  }

  private static Optional<Instant> instant(ResultSet rs, String column) throws SQLException {
    return Optional.ofNullable(rs.getObject(column, OffsetDateTime.class))
        .map(OffsetDateTime::toInstant);
  }
}
