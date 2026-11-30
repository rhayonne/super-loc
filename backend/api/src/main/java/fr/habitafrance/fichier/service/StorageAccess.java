package fr.habitafrance.fichier.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.InvalidObjectPathException;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.time.Duration;

/** Colaborador comum: limite por usuário e tradução « caminho inválido » -> 400. */
final class StorageAccess {
  private final Throttle throttle;
  private final RateRule perMinute;

  StorageAccess(Throttle throttle, StorageProperties props) {
    this.throttle = throttle;
    this.perMinute = new RateRule(props.perMinute(), Duration.ofMinutes(1));
  }

  void throttle(UserId caller) {
    throttle.check("storage", caller.toString(), perMinute);
  }

  static StorageObject parse(BucketName bucket, String path) {
    try {
      return StorageObject.parse(bucket, path);
    } catch (InvalidObjectPathException e) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "Chemin de fichier invalide.");
    }
  }
}
