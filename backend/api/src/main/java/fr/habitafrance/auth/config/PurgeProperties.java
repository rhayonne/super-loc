package fr.habitafrance.auth.config;

import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Purga de contas NUNCA confirmadas (E4d), por ambiente (nenhuma é segredo).
 *
 * <ul>
 *   <li>{@code unconfirmedAfterDays} ({@code AUTH_PURGE_UNCONFIRMED_DAYS}): idade mínima da conta
 *       pendente para ser purgada. Padrão 7 dias (o link de ativação vale 24 h; 7 dias dão folga
 *       para quem leu o e-mail tarde). Mínimo 1 dia: o banco recusa menos que isso.
 *   <li>{@code batchSize} ({@code AUTH_PURGE_BATCH_SIZE}): contas removidas por chamada ao banco
 *       (1..1000).
 * </ul>
 */
@ConfigurationProperties("api.auth.purge")
public record PurgeProperties(
    @DefaultValue("7") int unconfirmedAfterDays, @DefaultValue("500") int batchSize) {

  public PurgeProperties {
    if (unconfirmedAfterDays < 1) {
      throw new IllegalArgumentException("AUTH_PURGE_UNCONFIRMED_DAYS deve ser >= 1");
    }
    if (batchSize < 1 || batchSize > 1000) {
      throw new IllegalArgumentException("AUTH_PURGE_BATCH_SIZE deve estar entre 1 e 1000");
    }
  }

  public Duration olderThan() {
    return Duration.ofDays(unconfirmedAfterDays);
  }
}
