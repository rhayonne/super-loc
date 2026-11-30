package fr.habitafrance.fichier.repository;

import fr.habitafrance.shared.repository.CallerRights;
import java.util.UUID;
import org.springframework.stereotype.Repository;

/**
 * Os predicados SQL JÁ existentes (os mesmos das políticas de {@code storage.objects}), avaliados
 * com os direitos do chamador (somente leitura, papel {@code authenticated}, sem {@code
 * service_role}).
 */
@Repository
public class JdbcFileAccessRepository implements FileAccessRepository {
  private final CallerRights rights;

  public JdbcFileAccessRepository(CallerRights rights) {
    this.rights = rights;
  }

  @Override
  public boolean canAccessEdl(UUID user, long edlId) {
    return rights.read(
        user,
        db ->
            Boolean.TRUE.equals(
                db.sql("select public.can_access_edl(:id)")
                    .param("id", edlId)
                    .query(Boolean.class)
                    .single()));
  }

  @Override
  public boolean coffreDocumentReadable(UUID user, String storagePath) {
    return rights.read(
        user,
        db ->
            db.sql(
                    "select exists (select 1 from public.\"Documents_Locataire\" d "
                        + "where d.storage_path = :path and d.actif "
                        + "and (public.can_read_locataire_document(d.owner_id) "
                        + "or public.can_read_candidature_document(d.id)))")
                .param("path", storagePath)
                .query(Boolean.class)
                .single());
  }
}
