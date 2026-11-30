package fr.habitafrance.compte.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.shared.repository.UuidArrays;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

/** Chama {@code app_fn.profiles_get} / {@code profile_by_email} (sem claims na sessão). */
@Repository
public class JdbcProfilRepository implements ProfilRepository {
  private final JdbcClient jdbc;

  public JdbcProfilRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public Optional<Profil> find(UserId id) {
    return findAll(List.of(id)).stream().findFirst();
  }

  @Override
  public List<Profil> findAll(Collection<UserId> ids) {
    if (ids.isEmpty()) {
      return List.of();
    }
    return jdbc.sql("select * from app_fn.profiles_get(cast(:ids as uuid[]))")
        .param("ids", UuidArrays.literal(ids.stream().map(UserId::value).toList()))
        .query(JdbcProfilRepository::map)
        .list();
  }

  @Override
  public Optional<Profil> findByEmail(String email) {
    return jdbc.sql("select * from app_fn.profile_by_email(:email)")
        .param("email", email)
        .query(JdbcProfilRepository::map)
        .optional();
  }

  private static Profil map(ResultSet rs, int n) throws SQLException {
    long entreprise = rs.getLong("o_entreprise_id");
    boolean semEntreprise = rs.wasNull();
    UUID invited = rs.getObject("o_invited_by", UUID.class);
    OffsetDateTime created = rs.getObject("o_created_at", OffsetDateTime.class);
    return new Profil(
        new UserId(rs.getObject("o_id", UUID.class)),
        rs.getString("o_email"),
        rs.getString("o_full_name"),
        rs.getString("o_phone"),
        rs.getBoolean("o_active"),
        semEntreprise ? OptionalLong.empty() : OptionalLong.of(entreprise),
        TypeCompte.fromCode(rs.getString("o_type_code")),
        Optional.ofNullable(invited).map(UserId::new),
        Optional.ofNullable(created).map(OffsetDateTime::toInstant));
  }
}
