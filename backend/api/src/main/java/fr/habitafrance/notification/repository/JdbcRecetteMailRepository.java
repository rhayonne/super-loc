package fr.habitafrance.notification.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.model.RecetteContext;
import fr.habitafrance.shared.repository.CallerRights;
import java.math.BigDecimal;
import java.sql.Array;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcRecetteMailRepository implements RecetteMailRepository {
  private final JdbcClient jdbc;
  private final CallerRights rights;

  public JdbcRecetteMailRepository(JdbcClient jdbc, CallerRights rights) {
    this.jdbc = jdbc;
    this.rights = rights;
  }

  @Override
  public boolean isVisibleTo(UserId caller, long recetteId) {
    return rights.read(
        caller.value(),
        db ->
            db.sql("select exists (select 1 from public.\"Recettes\" where id = :id)")
                .param("id", recetteId)
                .query(Boolean.class)
                .single());
  }

  @Override
  public Optional<RecetteContext> context(long recetteId) {
    return jdbc.sql("select * from app_fn.recette_context(:id)")
        .param("id", recetteId)
        .query(
            (rs, n) -> {
              UUID locataire = rs.getObject("o_locataire_id", UUID.class);
              long edl = rs.getLong("o_edl_id");
              boolean semEdl = rs.wasNull();
              BigDecimal recu = rs.getBigDecimal("o_montant_recu");
              return new RecetteContext(
                  new UserId(rs.getObject("o_owner_id", UUID.class)),
                  Optional.ofNullable(locataire).map(UserId::new),
                  semEdl ? OptionalLong.empty() : OptionalLong.of(edl),
                  rs.getString("o_sens"),
                  rs.getString("o_notes"),
                  rs.getString("o_statut"),
                  rs.getBigDecimal("o_montant"),
                  Optional.ofNullable(recu),
                  rs.getObject("o_date_echeance", LocalDate.class),
                  rs.getString("o_immeuble_name"),
                  rs.getString("o_chambre_name"),
                  rs.getString("o_owner_full_name"),
                  uuids(rs.getArray("o_tenant_ids")));
            })
        .optional();
  }

  @Override
  public boolean claim(long recetteId, String docType) {
    return Boolean.TRUE.equals(
        jdbc.sql("select public.claim_quittance_email(:id, :doc)")
            .param("id", recetteId)
            .param("doc", docType)
            .query(Boolean.class)
            .single());
  }

  @Override
  public void release(long recetteId, String docType) {
    jdbc.sql("select public.release_quittance_email(:id, :doc)")
        .param("id", recetteId)
        .param("doc", docType)
        .query()
        .listOfRows();
  }

  private static List<UserId> uuids(Array array) throws SQLException {
    List<UserId> ids = new ArrayList<>();
    if (array != null) {
      for (Object o : (Object[]) array.getArray()) {
        ids.add(new UserId((UUID) o));
      }
    }
    return ids;
  }
}
