package fr.habitafrance.notification.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.model.VisiteContext;
import fr.habitafrance.shared.repository.CallerRights;
import java.time.OffsetDateTime;
import java.util.Optional;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcVisiteRepository implements VisiteRepository {
  private final JdbcClient jdbc;
  private final CallerRights rights;

  public JdbcVisiteRepository(JdbcClient jdbc, CallerRights rights) {
    this.jdbc = jdbc;
    this.rights = rights;
  }

  @Override
  public boolean isVisibleTo(UserId caller, long visiteId) {
    return rights.read(
        caller.value(),
        db ->
            db.sql("select exists (select 1 from public.\"Visites\" where id = :id)")
                .param("id", visiteId)
                .query(Boolean.class)
                .single());
  }

  @Override
  public Optional<VisiteContext> context(long visiteId) {
    return jdbc.sql("select * from app_fn.visite_context(:id)")
        .param("id", visiteId)
        .query(
            (rs, n) -> {
              OffsetDateTime debut = rs.getObject("o_heure_debut", OffsetDateTime.class);
              OffsetDateTime fin = rs.getObject("o_heure_fin", OffsetDateTime.class);
              return new VisiteContext(
                  rs.getString("o_type_visite"),
                  rs.getString("o_nom_visiteur"),
                  rs.getString("o_invite_email"),
                  rs.getString("o_invite_nom"),
                  rs.getString("o_locataire_email"),
                  rs.getString("o_owner_full_name"),
                  rs.getString("o_immeuble_name"),
                  rs.getString("o_immeuble_address"),
                  debut == null ? null : debut.toInstant(),
                  fin == null ? null : fin.toInstant(),
                  rs.getString("o_notes"));
            })
        .optional();
  }

  @Override
  public void markNotified(long visiteId) {
    jdbc.sql("select app_fn.visite_mark_notified(:id)").param("id", visiteId).query().listOfRows();
  }
}
