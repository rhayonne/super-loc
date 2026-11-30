package fr.habitafrance.fichier.service;

import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.PresignedUpload;
import fr.habitafrance.fichier.model.StoredFile;
import fr.habitafrance.fichier.model.StoredMeta;
import fr.habitafrance.fichier.repository.FileStore;
import java.io.ByteArrayInputStream;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** Armazenamento falso em memória: os testes de serviço não precisam do Garage. */
final class InMemoryFileStore implements FileStore {
  record Obj(byte[] bytes, String contentType, String cacheControl) {}

  final Map<String, Obj> objects = new HashMap<>();
  final List<String> calls = new ArrayList<>();
  Duration lastTtl;
  String lastCacheControl;
  long lastSize;

  static String id(BucketName b, String key) {
    return b.id() + "/" + key;
  }

  void put(BucketName b, String key, byte[] bytes, String contentType) {
    objects.put(id(b, key), new Obj(bytes, contentType, "x"));
  }

  boolean has(BucketName b, String key) {
    return objects.containsKey(id(b, key));
  }

  @Override
  public PresignedUpload presignUpload(
      BucketName bucket, String key, FileType type, long size, String cacheControl, Duration ttl) {
    calls.add("presignUpload " + id(bucket, key));
    lastTtl = ttl;
    lastCacheControl = cacheControl;
    lastSize = size;
    return new PresignedUpload(
        "http://s3.test/" + id(bucket, key) + "?sig=1",
        Map.of(
            "content-type",
            type.contentType(),
            "cache-control",
            cacheControl,
            "content-length",
            Long.toString(size)));
  }

  @Override
  public String presignDownload(BucketName bucket, String key, Duration ttl) {
    calls.add("presignDownload " + id(bucket, key));
    lastTtl = ttl;
    return "http://s3.test/" + id(bucket, key) + "?get=1";
  }

  @Override
  public Optional<StoredMeta> head(BucketName bucket, String key) {
    return Optional.ofNullable(objects.get(id(bucket, key)))
        .map(o -> new StoredMeta(o.bytes().length, o.contentType()));
  }

  @Override
  public byte[] readHead(BucketName bucket, String key, int count) {
    byte[] b = objects.get(id(bucket, key)).bytes();
    return Arrays.copyOf(b, Math.min(count, b.length));
  }

  @Override
  public void copy(
      BucketName from,
      String fromKey,
      BucketName to,
      String toKey,
      String contentType,
      String cacheControl) {
    calls.add("copy " + id(from, fromKey) + " -> " + id(to, toKey));
    Obj o = objects.get(id(from, fromKey));
    objects.put(id(to, toKey), new Obj(o.bytes(), contentType, cacheControl));
  }

  @Override
  public Optional<StoredFile> open(BucketName bucket, String key) {
    return Optional.ofNullable(objects.get(id(bucket, key)))
        .map(
            o ->
                new StoredFile(
                    new ByteArrayInputStream(o.bytes()), o.bytes().length, o.contentType()));
  }

  @Override
  public void delete(BucketName bucket, String key) {
    calls.add("delete " + id(bucket, key));
    objects.remove(id(bucket, key));
  }
}
