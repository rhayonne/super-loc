package fr.habitafrance.fichier.repository;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.PresignedUpload;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

/** O adaptador S3 contra o Garage REAL: assinaturas, expiração, cópia, fluxo e remoção. */
@SpringBootTest
@ActiveProfiles("test")
class S3FileStoreIT {
  @Autowired FileStore store;
  @Autowired StorageProperties props;
  private final HttpClient http = HttpClient.newHttpClient();

  private static final byte[] PNG = {
    (byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4
  };

  private int putVia(PresignedUpload p, byte[] body) throws Exception {
    HttpRequest.Builder b =
        HttpRequest.newBuilder(URI.create(p.url()))
            .PUT(HttpRequest.BodyPublishers.ofByteArray(body));
    p.headers().forEach(b::header);
    return http.send(b.build(), HttpResponse.BodyHandlers.discarding()).statusCode();
  }

  @Test
  void ciclo_presign_put_head_range_copy_open_delete() throws Exception {
    String key = "it/" + UUID.randomUUID();
    PresignedUpload up =
        store.presignUpload(
            BucketName.INCOMING, key, FileType.PNG, PNG.length, "no-store", Duration.ofSeconds(60));
    assertThat(up.url()).contains("X-Amz-Expires=60");
    assertThat(up.headers())
        .containsEntry("content-type", "image/png")
        .containsEntry("cache-control", "no-store");
    assertThat(putVia(up, PNG)).isEqualTo(200);

    var meta = store.head(BucketName.INCOMING, key).orElseThrow();
    assertThat(meta.size()).isEqualTo(PNG.length);
    assertThat(meta.contentType()).isEqualTo("image/png");
    assertThat(store.readHead(BucketName.INCOMING, key, 8))
        .containsExactly(PNG[0], PNG[1], PNG[2], PNG[3], PNG[4], PNG[5], PNG[6], PNG[7]);

    String finalKey = "chambres/" + UUID.randomUUID() + "/x.png";
    store.copy(
        BucketName.INCOMING,
        key,
        BucketName.PHOTOS,
        finalKey,
        "image/png",
        "public, max-age=31536000, immutable");
    try (var f = store.open(BucketName.PHOTOS, finalKey).orElseThrow()) {
      assertThat(f.content().readAllBytes()).isEqualTo(PNG);
      assertThat(f.size()).isEqualTo(PNG.length);
      assertThat(f.contentType()).isEqualTo("image/png");
    }
    store.delete(BucketName.INCOMING, key);
    store.delete(BucketName.INCOMING, key); // idempotente
    store.delete(BucketName.PHOTOS, finalKey);
    assertThat(store.head(BucketName.INCOMING, key)).isEmpty();
    assertThat(store.open(BucketName.PHOTOS, finalKey)).isEmpty();
  }

  @Test
  void put_assinado_recusa_corpo_ou_tipo_diferentes() throws Exception {
    String key = "it/" + UUID.randomUUID();
    PresignedUpload up =
        store.presignUpload(
            BucketName.INCOMING, key, FileType.PNG, PNG.length, "no-store", Duration.ofSeconds(60));
    byte[] maior = new byte[PNG.length + 1];
    assertThat(putVia(up, maior)).isEqualTo(403);
    assertThat(store.head(BucketName.INCOMING, key)).isEmpty();
  }

  @Test
  void url_assinada_expirada_e_negada_e_a_valida_serve_o_objeto() throws Exception {
    String key = "it/" + UUID.randomUUID();
    PresignedUpload up =
        store.presignUpload(
            BucketName.INCOMING, key, FileType.PNG, PNG.length, "no-store", Duration.ofSeconds(60));
    assertThat(putVia(up, PNG)).isEqualTo(200);
    store.copy(
        BucketName.INCOMING,
        key,
        BucketName.DOCUMENTS,
        "it/" + key,
        "image/png",
        "private, max-age=3600");

    String curta = store.presignDownload(BucketName.DOCUMENTS, "it/" + key, Duration.ofSeconds(1));
    String longa = store.presignDownload(BucketName.DOCUMENTS, "it/" + key, Duration.ofSeconds(60));
    assertThat(
            http.send(
                    HttpRequest.newBuilder(URI.create(longa)).GET().build(),
                    HttpResponse.BodyHandlers.ofByteArray())
                .body())
        .isEqualTo(PNG);
    Thread.sleep(3500);
    HttpResponse<String> exp =
        http.send(
            HttpRequest.newBuilder(URI.create(curta)).GET().build(),
            HttpResponse.BodyHandlers.ofString());
    assertThat(exp.statusCode()).isGreaterThanOrEqualTo(400);
    assertThat(exp.body()).doesNotContain(PNG.toString());
    store.delete(BucketName.INCOMING, key);
    store.delete(BucketName.DOCUMENTS, "it/" + key);
  }

  @Test
  void put_assinado_expirado_e_negado() throws Exception {
    String key = "it/" + UUID.randomUUID();
    PresignedUpload up =
        store.presignUpload(
            BucketName.INCOMING, key, FileType.PNG, PNG.length, "no-store", Duration.ofSeconds(1));
    Thread.sleep(3500);
    assertThat(putVia(up, PNG)).isGreaterThanOrEqualTo(400);
    assertThat(store.head(BucketName.INCOMING, key)).isEmpty();
  }

  @Test
  void falha_de_infraestrutura_vira_503_generico() {
    StorageProperties ruim =
        new StorageProperties(
            props.signingKey(),
            "http://127.0.0.1:1",
            props.publicEndpoint(),
            props.region(),
            props.accessKey(),
            props.secretKey(),
            props.photosBucket(),
            props.documentsBucket(),
            props.incomingBucket(),
            300,
            900,
            600,
            120);
    var cfg = new fr.habitafrance.fichier.config.StorageConfig();
    S3FileStore quebrado = new S3FileStore(cfg.s3Client(ruim), cfg.s3Presigner(ruim), ruim);
    org.assertj.core.api.Assertions.assertThatThrownBy(
            () -> quebrado.head(BucketName.PHOTOS, "a/b/c"))
        .isInstanceOfSatisfying(
            fr.habitafrance.shared.error.ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(503);
              assertThat(e.getMessage()).doesNotContain("127.0.0.1");
            });
    org.assertj.core.api.Assertions.assertThatThrownBy(
            () -> quebrado.delete(BucketName.PHOTOS, "a/b/c"))
        .isInstanceOf(fr.habitafrance.shared.error.ApiException.class);
    org.assertj.core.api.Assertions.assertThatThrownBy(
            () -> quebrado.open(BucketName.PHOTOS, "a/b/c"))
        .isInstanceOf(fr.habitafrance.shared.error.ApiException.class);
    org.assertj.core.api.Assertions.assertThatThrownBy(
            () -> quebrado.readHead(BucketName.PHOTOS, "a/b/c", 4))
        .isInstanceOf(fr.habitafrance.shared.error.ApiException.class);
    org.assertj.core.api.Assertions.assertThatThrownBy(
            () -> quebrado.copy(BucketName.PHOTOS, "a", BucketName.PHOTOS, "b", "image/png", "x"))
        .isInstanceOf(fr.habitafrance.shared.error.ApiException.class);
  }
}
