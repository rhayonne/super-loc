package fr.habitafrance.shared.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Limites por IP em janelas de 5 min (contrato § 16.5): 30 login+signup, 150 refresh, 30 redeem.
 */
@ConfigurationProperties("api.rate-limit")
public record RateLimitProperties(
    @DefaultValue("30") int authPer5min,
    @DefaultValue("150") int refreshPer5min,
    @DefaultValue("30") int redeemPer5min,
    @DefaultValue("50000") int maxTrackedKeys) {}
