package fr.habitafrance.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/** Configuração de auth lida do ambiente (.env). Nenhum valor secreto tem default. */
@ConfigurationProperties("api.auth")
public record AuthProperties(
    String jwtSecret,
    @DefaultValue("900") int jwtExpirySeconds,
    @DefaultValue("30") int refreshTtlDays,
    @DefaultValue("10") int refreshReuseSeconds,
    @DefaultValue("1") int loginDelayBaseSeconds,
    @DefaultValue("300") int loginDelayMaxSeconds,
    @DefaultValue("86400") long activationLinkTtlSeconds,
    @DefaultValue Password password) {

  /** Segredo mínimo: 64 bytes (é o mesmo do PostgREST; quem o tem forja qualquer papel). */
  public static final int MIN_SECRET_BYTES = 64;

  public AuthProperties {
    if (jwtSecret == null
        || jwtSecret.getBytes(java.nio.charset.StandardCharsets.UTF_8).length < MIN_SECRET_BYTES) {
      throw new IllegalArgumentException(
          "AUTH_JWT_SECRET ausente ou com menos de " + MIN_SECRET_BYTES + " bytes");
    }
  }

  public long refreshTtlSeconds() {
    return refreshTtlDays * 86_400L;
  }

  /**
   * Parâmetros do argon2id (mínimo OWASP: m=19 MiB, t=2, p=1). {@code concurrency} = hashes
   * simultâneos (teto de RAM transitória ≈ concurrency x 19 MiB); {@code queueTimeoutMs} = quanto
   * esperar por uma vaga antes de responder 429.
   */
  public record Password(
      @DefaultValue("19456") int memoryKib,
      @DefaultValue("4") int iterations,
      @DefaultValue("1") int parallelism,
      @DefaultValue("2") int concurrency,
      @DefaultValue("2000") int queueTimeoutMs) {}
}
