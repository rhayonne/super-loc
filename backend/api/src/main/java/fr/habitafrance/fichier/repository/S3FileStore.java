package fr.habitafrance.fichier.repository;

import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.PresignedUpload;
import fr.habitafrance.fichier.model.StoredFile;
import fr.habitafrance.fichier.model.StoredMeta;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import software.amazon.awssdk.core.ResponseInputStream;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.CopyObjectRequest;
import software.amazon.awssdk.services.s3.model.DeleteObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectResponse;
import software.amazon.awssdk.services.s3.model.HeadObjectRequest;
import software.amazon.awssdk.services.s3.model.MetadataDirective;
import software.amazon.awssdk.services.s3.model.NoSuchKeyException;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.model.S3Exception;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;
import software.amazon.awssdk.services.s3.presigner.model.GetObjectPresignRequest;
import software.amazon.awssdk.services.s3.presigner.model.PutObjectPresignRequest;

/**
 * Garage via AWS SDK v2. O {@code S3Client} fala com o endpoint INTERNO; o {@code S3Presigner}
 * calcula as URLs para o endpoint PÚBLICO (host e path entram na assinatura). Tipo, tamanho e
 * Cache-Control do PUT vão DENTRO da assinatura: o Garage recusa (403) se o cliente trocar qualquer
 * um. Falha de infraestrutura = 503 genérico; no log vai só a classe da exceção.
 */
public class S3FileStore implements FileStore {
  private static final Logger LOG = LoggerFactory.getLogger(S3FileStore.class);
  private final S3Client s3;
  private final S3Presigner presigner;
  private final StorageProperties props;

  public S3FileStore(S3Client s3, S3Presigner presigner, StorageProperties props) {
    this.s3 = s3;
    this.presigner = presigner;
    this.props = props;
  }

  private String name(BucketName bucket) {
    return switch (bucket) {
      case PHOTOS -> props.photosBucket();
      case DOCUMENTS -> props.documentsBucket();
      case INCOMING -> props.incomingBucket();
    };
  }

  @Override
  public PresignedUpload presignUpload(
      BucketName bucket, String key, FileType type, long size, String cacheControl, Duration ttl) {
    try {
      var presigned =
          presigner.presignPutObject(
              PutObjectPresignRequest.builder()
                  .signatureDuration(ttl)
                  .putObjectRequest(
                      PutObjectRequest.builder()
                          .bucket(name(bucket))
                          .key(key)
                          .contentType(type.contentType())
                          .cacheControl(cacheControl)
                          .contentLength(size)
                          .build())
                  .build());
      // o cliente envia estes dois; host e content-length o próprio HTTP calcula
      Map<String, String> headers = new LinkedHashMap<>();
      headers.put("content-type", type.contentType());
      headers.put("cache-control", cacheControl);
      return new PresignedUpload(presigned.url().toString(), headers);
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public String presignDownload(BucketName bucket, String key, Duration ttl) {
    try {
      return presigner
          .presignGetObject(
              GetObjectPresignRequest.builder()
                  .signatureDuration(ttl)
                  .getObjectRequest(
                      GetObjectRequest.builder().bucket(name(bucket)).key(key).build())
                  .build())
          .url()
          .toString();
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public Optional<StoredMeta> head(BucketName bucket, String key) {
    try {
      var r = s3.headObject(HeadObjectRequest.builder().bucket(name(bucket)).key(key).build());
      return Optional.of(new StoredMeta(r.contentLength(), r.contentType()));
    } catch (NoSuchKeyException e) {
      return Optional.empty();
    } catch (S3Exception e) {
      if (e.statusCode() == 404) {
        return Optional.empty();
      }
      throw unavailable(e);
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public byte[] readHead(BucketName bucket, String key, int count) {
    try {
      return s3.getObjectAsBytes(
              GetObjectRequest.builder()
                  .bucket(name(bucket))
                  .key(key)
                  .range("bytes=0-" + (count - 1))
                  .build())
          .asByteArray();
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public void copy(
      BucketName from,
      String fromKey,
      BucketName to,
      String toKey,
      String contentType,
      String cacheControl) {
    try {
      s3.copyObject(
          CopyObjectRequest.builder()
              .sourceBucket(name(from))
              .sourceKey(fromKey)
              .destinationBucket(name(to))
              .destinationKey(toKey)
              .metadataDirective(MetadataDirective.REPLACE)
              .contentType(contentType)
              .cacheControl(cacheControl)
              .build());
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public Optional<StoredFile> open(BucketName bucket, String key) {
    try {
      ResponseInputStream<GetObjectResponse> in =
          s3.getObject(GetObjectRequest.builder().bucket(name(bucket)).key(key).build());
      GetObjectResponse r = in.response();
      return Optional.of(new StoredFile(in, r.contentLength(), r.contentType()));
    } catch (NoSuchKeyException e) {
      return Optional.empty();
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  @Override
  public void delete(BucketName bucket, String key) {
    try {
      s3.deleteObject(DeleteObjectRequest.builder().bucket(name(bucket)).key(key).build());
    } catch (SdkException e) {
      throw unavailable(e);
    }
  }

  private static ApiException unavailable(SdkException e) {
    LOG.warn("armazenamento indisponível ({})", e.getClass().getSimpleName());
    return new ApiException(ErrorCode.STORAGE_UNAVAILABLE);
  }
}
