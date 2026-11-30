package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileDownload;
import fr.habitafrance.fichier.model.SignedRead;
import fr.habitafrance.fichier.model.StorageArea;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.repository.FileStore;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.time.Duration;

public class DefaultDownloadService implements DownloadService {
  private static final int MIN_SECONDS = 60;
  private final FileAuthorizer authorizer;
  private final FileStore store;
  private final StorageAccess access;
  private final StorageProperties props;

  public DefaultDownloadService(
      FileAuthorizer authorizer, FileStore store, Throttle throttle, StorageProperties props) {
    this.authorizer = authorizer;
    this.store = store;
    this.access = new StorageAccess(throttle, props);
    this.props = props;
  }

  @Override
  public FileDownload open(UserId caller, BucketName bucket, String path) {
    access.throttle(caller);
    StorageObject object = StorageAccess.parse(bucket, path);
    authorizer.requireRead(caller, object);
    return store
        .open(bucket, object.path().value())
        .map(f -> new FileDownload(f, object.cacheControl()))
        .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND));
  }

  @Override
  public SignedRead sign(UserId caller, BucketName bucket, String path, int expiresInSeconds) {
    access.throttle(caller);
    StorageObject object = StorageAccess.parse(bucket, path);
    authorizer.requireRead(caller, object);
    // assinaturas, cofre e fotos públicas nunca recebem URL reutilizável: leitura em fluxo / URL
    // pública
    if (object.isSensitive() || object.area() == StorageArea.PUBLIC_PHOTO) {
      throw new ApiException(ErrorCode.PRESIGN_NOT_ALLOWED);
    }
    int seconds = Math.max(MIN_SECONDS, Math.min(expiresInSeconds, props.readUrlMaxSeconds()));
    return new SignedRead(
        store.presignDownload(bucket, object.path().value(), Duration.ofSeconds(seconds)), seconds);
  }
}
