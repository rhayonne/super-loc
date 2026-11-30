package fr.habitafrance.fichier.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.HashMap;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.test.web.servlet.MockMvc;
import tools.jackson.databind.JsonNode;

/** Base dos ITs de arquivos: banco real (sandbox) + Garage real (rede do compose). */
abstract class StorageHttpSupport {
  static final byte[] PNG = png(64);
  static final byte[] JPEG = jpeg(64);
  static final byte[] PDF = pdf(64);

  @Autowired MockMvc mvc;
  @Autowired AccessTokenIssuer issuer;
  @Autowired RateLimiter limiter;
  World world;
  Api api;
  final HttpClient http = HttpClient.newHttpClient();

  @BeforeEach
  void abre() {
    world = new World(issuer);
    api = new Api(mvc);
    limiter.reset();
  }

  @AfterEach
  void fecha() {
    world.close();
  }

  static byte[] png(int n) {
    byte[] b = new byte[n];
    byte[] sig = {(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    System.arraycopy(sig, 0, b, 0, sig.length);
    return b;
  }

  static byte[] jpeg(int n) {
    byte[] b = new byte[n];
    b[0] = (byte) 0xFF;
    b[1] = (byte) 0xD8;
    b[2] = (byte) 0xFF;
    return b;
  }

  static byte[] pdf(int n) {
    byte[] b = new byte[n];
    byte[] sig = "%PDF-1.7\n".getBytes();
    System.arraycopy(sig, 0, b, 0, sig.length);
    return b;
  }

  /** « Quero enviar »: devolve o JSON do slot (status 200) ou falha o teste. */
  JsonNode slot(String token, String folder, String contentType, long size) throws Exception {
    Api.Resp r = uploadUrl(token, folder, contentType, size);
    assertThat(r.status()).as(r.raw()).isEqualTo(200);
    return r.body();
  }

  Api.Resp uploadUrl(String token, String folder, String contentType, long size) throws Exception {
    return api.post(
        "/storage/v1/object/upload-url",
        Map.of("folder", folder, "content_type", contentType, "size", size),
        token);
  }

  /** PUT direto ao Garage pela URL assinada, com os cabeçalhos que o servidor mandou. */
  int put(JsonNode slot, byte[] body) throws Exception {
    return put(slot, body, Map.of());
  }

  int put(JsonNode slot, byte[] body, Map<String, String> override) throws Exception {
    HttpRequest.Builder b =
        HttpRequest.newBuilder(URI.create(slot.path("url").asString()))
            .PUT(HttpRequest.BodyPublishers.ofByteArray(body));
    Map<String, String> headers = new HashMap<>();
    slot.path("headers")
        .properties()
        .forEach(e -> headers.put(e.getKey(), e.getValue().asString()));
    headers.putAll(override);
    headers.forEach(b::header);
    return http.send(b.build(), HttpResponse.BodyHandlers.discarding()).statusCode();
  }

  Api.Resp commit(String token, JsonNode slot) throws Exception {
    return api.post(
        "/storage/v1/object/commit", Map.of("ticket", slot.path("ticket").asString()), token);
  }

  /** Envia de ponta a ponta e devolve o caminho final. */
  String upload(String token, String folder, String contentType, byte[] body) throws Exception {
    JsonNode s = slot(token, folder, contentType, body.length);
    assertThat(put(s, body)).isEqualTo(200);
    Api.Resp c = commit(token, s);
    assertThat(c.status()).as(c.raw()).isEqualTo(200);
    return c.body().path("path").asString();
  }
}
