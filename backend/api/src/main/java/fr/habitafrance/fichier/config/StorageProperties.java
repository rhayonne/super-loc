package fr.habitafrance.fichier.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Arquivos (Garage/S3). Tudo vem do ambiente (.env); nenhum segredo versionado. {@code endpoint} é
 * o acesso INTERNO (HEAD, cópia, remoção, leitura em fluxo); {@code publicEndpoint} é o host que o
 * NAVEGADOR alcança e para o qual as URLs pré-assinadas são calculadas (o SigV4 cobre host e path).
 * Sem {@code signingKey} as rotas {@code /storage/v1} respondem 503.
 */
@ConfigurationProperties("api.storage")
public record StorageProperties(
    String signingKey,
    @DefaultValue("http://garage:3900") String endpoint,
    @DefaultValue("http://127.0.0.1:54433") String publicEndpoint,
    @DefaultValue("garage") String region,
    String accessKey,
    String secretKey,
    @DefaultValue("photos") String photosBucket,
    @DefaultValue("documents") String documentsBucket,
    @DefaultValue("incoming") String incomingBucket,
    @DefaultValue("300") int uploadUrlSeconds,
    @DefaultValue("900") int ticketSeconds,
    @DefaultValue("600") int readUrlMaxSeconds,
    @DefaultValue("120") int perMinute) {

  /** Mínimo de bytes da chave do recibo (HMAC-SHA256). */
  public static final int MIN_SIGNING_KEY_BYTES = 32;

  public StorageProperties {
    signingKey = signingKey == null ? "" : signingKey;
    accessKey = accessKey == null ? "" : accessKey;
    secretKey = secretKey == null ? "" : secretKey;
  }

  /** A funcionalidade só liga com a chave de recibos e as credenciais S3. */
  public boolean enabled() {
    return !signingKey.isBlank() && !accessKey.isBlank() && !secretKey.isBlank();
  }
}
