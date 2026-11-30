package fr.habitafrance.edl.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.shared.repository.CallerRights;
import java.sql.Array;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class JdbcEdlRepository implements EdlRepository {
  private final JdbcClient jdbc;
  private final CallerRights rights;

  public JdbcEdlRepository(JdbcClient jdbc, CallerRights rights) {
    this.jdbc = jdbc;
    this.rights = rights;
  }

  @Override
  public boolean isVisibleTo(UserId caller, long edlId) {
    return rights.read(
        caller.value(),
        db ->
            db.sql("select exists (select 1 from public.etat_de_lieux where id = :id)")
                .param("id", edlId)
                .query(Boolean.class)
                .single());
  }

  @Override
  public Optional<EdlContext> context(long edlId) {
    return jdbc.sql("select * from app_fn.edl_context(:id)")
        .param("id", edlId)
        .query(JdbcEdlRepository::map)
        .optional();
  }

  @Override
  public boolean isPreneur(long edlId, UserId user) {
    return Boolean.TRUE.equals(
        jdbc.sql("select app_fn.edl_is_preneur(:edl, :user)")
            .param("edl", edlId)
            .param("user", user.value())
            .query(Boolean.class)
            .single());
  }

  @Override
  public long contractCountOf(UserId tenant) {
    return jdbc.sql("select app_fn.edl_count_for_tenant(:user)")
        .param("user", tenant.value())
        .query(Long.class)
        .single();
  }

  private static EdlContext map(ResultSet rs, int n) throws SQLException {
    UUID locataire = rs.getObject("o_locataire_id", UUID.class);
    long entreprise = rs.getLong("o_entreprise_id");
    boolean semEntreprise = rs.wasNull();
    return new EdlContext(
        rs.getLong("o_id"),
        rs.getString("o_type_edl"),
        rs.getString("o_partie"),
        rs.getString("o_type_bail"),
        new UserId(rs.getObject("o_proprietaire_id", UUID.class)),
        Optional.ofNullable(locataire).map(UserId::new),
        semEntreprise ? OptionalLong.empty() : OptionalLong.of(entreprise),
        rs.getString("o_date_etat_lieux"),
        rs.getString("o_date_debut_bail"),
        rs.getString("o_montant"),
        rs.getString("o_proprietaire_signature_url"),
        rs.getString("o_locataire_signature_url"),
        rs.getString("o_proprietaire_signed_at"),
        rs.getString("o_locataire_signed_at"),
        rs.getBoolean("o_bail_prop_signed"),
        rs.getBoolean("o_bail_loc_signed"),
        rs.getString("o_owner_email"),
        rs.getString("o_owner_full_name"),
        rs.getString("o_immeuble_name"),
        rs.getString("o_chambre_name"),
        uuids(rs.getArray("o_tenant_ids")),
        rs.getInt("o_nb_echeances"));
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
