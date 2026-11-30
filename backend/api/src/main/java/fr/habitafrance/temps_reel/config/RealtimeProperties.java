package fr.habitafrance.temps_reel.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Tempo real (E9a). Tudo vem do .env; valores absurdos derrubam a subida (nunca um limite « solto
 * »).
 */
@ConfigurationProperties("api.realtime")
public record RealtimeProperties(
    @DefaultValue("5") int maxPerUser,
    @DefaultValue("500") int maxTotal,
    @DefaultValue("15") int heartbeatSeconds,
    @DefaultValue("64") int queueCapacity,
    @DefaultValue("1000") int replayBuffer,
    @DefaultValue("30") int revalidateSeconds,
    @DefaultValue("500") int reconnectMinMillis,
    @DefaultValue("30000") int reconnectMaxMillis,
    @DefaultValue("30") int keepaliveSeconds) {

  public RealtimeProperties {
    if (maxPerUser < 1
        || maxTotal < 1
        || heartbeatSeconds < 1
        || queueCapacity < 2
        || replayBuffer < 0
        || revalidateSeconds < 1
        || reconnectMinMillis < 1
        || reconnectMaxMillis < reconnectMinMillis
        || keepaliveSeconds < 1) {
      throw new IllegalArgumentException("api.realtime.*: valores fora do intervalo");
    }
  }
}
