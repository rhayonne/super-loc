package fr.habitafrance.fichier.repository;

import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.PresignedUpload;
import fr.habitafrance.fichier.model.StoredFile;
import fr.habitafrance.fichier.model.StoredMeta;
import java.time.Duration;
import java.util.Optional;

/**
 * Porta do armazenamento de objetos (S3: Garage). O serviço só conhece esta interface; qualquer
 * falha de infraestrutura vira {@code ApiException(STORAGE_UNAVAILABLE)} (503), nunca detalhe
 * interno.
 */
public interface FileStore {
  /**
   * PUT pré-assinado para um objeto de staging: tipo, tamanho exato e Cache-Control vão DENTRO da
   * assinatura (o Garage recusa 403 se o cliente trocar qualquer um).
   */
  PresignedUpload presignUpload(
      BucketName bucket, String key, FileType type, long size, String cacheControl, Duration ttl);

  /** GET pré-assinado (somente para conteúdo não sensível). */
  String presignDownload(BucketName bucket, String key, Duration ttl);

  Optional<StoredMeta> head(BucketName bucket, String key);

  /** Primeiros {@code count} bytes (para conferir a assinatura binária). */
  byte[] readHead(BucketName bucket, String key, int count);

  /** Copia SUBSTITUINDO tipo e Cache-Control (o servidor decide; nada vem do cliente). */
  void copy(
      BucketName from,
      String fromKey,
      BucketName to,
      String toKey,
      String contentType,
      String cacheControl);

  Optional<StoredFile> open(BucketName bucket, String key);

  /** Idempotente: apagar o que não existe não é erro. */
  void delete(BucketName bucket, String key);
}
