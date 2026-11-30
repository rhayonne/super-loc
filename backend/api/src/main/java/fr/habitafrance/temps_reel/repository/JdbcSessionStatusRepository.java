package fr.habitafrance.temps_reel.repository;

import fr.habitafrance.shared.repository.UuidArrays;
import fr.habitafrance.temps_reel.model.SessionRef;
import java.util.Collection;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcSessionStatusRepository implements SessionStatusRepository {
  private final JdbcClient jdbc;

  public JdbcSessionStatusRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  @Override
  public Set<UUID> stillValid(Collection<SessionRef> sessions) {
    if (sessions.isEmpty()) {
      return Set.of();
    }
    List<UUID> ids = sessions.stream().map(SessionRef::session).toList();
    List<UUID> users = sessions.stream().map(SessionRef::user).toList();
    return new HashSet<>(
        jdbc.sql(
                "select s from app_auth.sessions_valid_many(cast(:s as uuid[]), cast(:u as uuid[])) s")
            .param("s", UuidArrays.literal(ids))
            .param("u", UuidArrays.literal(users))
            .query(UUID.class)
            .list());
  }
}
