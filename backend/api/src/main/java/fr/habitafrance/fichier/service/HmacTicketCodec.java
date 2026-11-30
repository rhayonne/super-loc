package fr.habitafrance.fichier.service;

import fr.habitafrance.fichier.config.StorageProperties;
import fr.habitafrance.fichier.model.BucketName;
import fr.habitafrance.fichier.model.FileType;
import fr.habitafrance.fichier.model.StorageObject;
import fr.habitafrance.fichier.model.UploadTicket;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.time.Clock;
import java.time.Instant;
import java.util.Base64;
import java.util.Optional;
import java.util.UUID;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * Recibo = {@code base64url(carga) . base64url(HMAC-SHA256)}. A chave é a STORAGE_SIGNING_KEY
 * (domínio separado do JWT de login). Comparação em tempo constante; forma canônica obrigatória
 * (sem bits sobrando no base64); cada campo da carga é revalidado ao decodificar.
 */
public final class HmacTicketCodec implements TicketCodec {
  private static final String VERSION = "1";
  private static final String HMAC = "HmacSHA256";
  private static final int MAX_TOKEN = 2048;
  private static final Base64.Encoder ENC = Base64.getUrlEncoder().withoutPadding();
  private static final Base64.Decoder DEC = Base64.getUrlDecoder();

  private final byte[] key;
  private final Clock clock;

  public HmacTicketCodec(byte[] key, Clock clock) {
    if (key == null || key.length < StorageProperties.MIN_SIGNING_KEY_BYTES) {
      throw new IllegalArgumentException("STORAGE_SIGNING_KEY curta demais (mínimo 32 bytes)");
    }
    this.key = key.clone();
    this.clock = clock;
  }

  @Override
  public String encode(UploadTicket t) {
    return signRaw(
        String.join(
            "|",
            VERSION,
            t.owner().toString(),
            t.target().bucket().id(),
            t.target().path().value(),
            t.incomingKey(),
            t.type().contentType(),
            Long.toString(t.size()),
            Long.toString(t.expiresAt().getEpochSecond())));
  }

  /** Assina uma carga já montada (também usado pelos testes para forjar cargas malformadas). */
  String signRaw(String payload) {
    byte[] body = payload.getBytes(StandardCharsets.UTF_8);
    return ENC.encodeToString(body) + "." + ENC.encodeToString(mac(body));
  }

  @Override
  public Optional<UploadTicket> decode(String token) {
    if (token == null || token.isEmpty() || token.length() > MAX_TOKEN) {
      return Optional.empty();
    }
    String[] parts = token.split("\\.", -1);
    if (parts.length != 2) {
      return Optional.empty();
    }
    try {
      byte[] body = DEC.decode(parts[0]);
      byte[] sig = DEC.decode(parts[1]);
      boolean canonical =
          ENC.encodeToString(body).equals(parts[0]) && ENC.encodeToString(sig).equals(parts[1]);
      if (!canonical || !MessageDigest.isEqual(mac(body), sig)) {
        return Optional.empty();
      }
      return parse(new String(body, StandardCharsets.UTF_8));
    } catch (RuntimeException e) {
      return Optional.empty();
    }
  }

  private Optional<UploadTicket> parse(String payload) {
    String[] f = payload.split("\\|", -1);
    if (f.length != 8 || !VERSION.equals(f[0])) {
      return Optional.empty();
    }
    UUID owner = UUID.fromString(f[1]);
    BucketName bucket = BucketName.fromApiId(f[2]).orElse(null);
    FileType type = FileType.ofContentType(f[5]).orElse(null);
    if (bucket == null || type == null) {
      return Optional.empty();
    }
    StorageObject target = StorageObject.parse(bucket, f[3]);
    long size = Long.parseLong(f[6]);
    Instant exp = Instant.ofEpochSecond(Long.parseLong(f[7]));
    if (!exp.isAfter(clock.instant())) {
      return Optional.empty();
    }
    return Optional.of(new UploadTicket(owner, target, f[4], type, size, exp));
  }

  private byte[] mac(byte[] data) {
    return hmac(HMAC, key, data);
  }

  /**
   * Algoritmo como parâmetro para o caminho de erro ser testável (HMAC-SHA256 sempre existe no
   * JDK).
   */
  static byte[] hmac(String algorithm, byte[] key, byte[] data) {
    try {
      Mac mac = Mac.getInstance(algorithm);
      mac.init(new SecretKeySpec(key, algorithm));
      return mac.doFinal(data);
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException("HMAC indisponível", e);
    }
  }
}
