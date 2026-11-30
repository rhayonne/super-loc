package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileStore;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.util.List;

public class DefaultRemovalService implements RemovalService {
  private static final int MAX_PATHS = 100;
  private final FileAuthorizer authorizer;
  private final FileStore store;
  private final StorageAccess access;

  public DefaultRemovalService(
      FileAuthorizer authorizer, FileStore store, Throttle throttle, StorageProperties props) {
    this.authorizer = authorizer;
    this.store = store;
    this.access = new StorageAccess(throttle, props);
  }

  @Override
  public List<String> remove(UserId caller, BucketName bucket, List<String> paths) {
    access.throttle(caller);
    if (paths == null || paths.isEmpty() || paths.size() > MAX_PATHS) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "Liste de fichiers invalide.");
    }
    List<StorageObject> objects = paths.stream().map(p -> StorageAccess.parse(bucket, p)).toList();
    // tudo ou nada: autoriza TODOS antes de apagar qualquer um
    objects.forEach(o -> authorizer.requireDelete(caller, o));
    objects.forEach(o -> store.delete(bucket, o.path().value()));
    return objects.stream().map(o -> o.path().value()).toList();
  }
}
