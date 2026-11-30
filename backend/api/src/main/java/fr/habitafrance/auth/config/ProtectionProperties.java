package fr.habitafrance.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Proteções da E4c (todas por ambiente, nenhuma é segredo).
 *
 * <ul>
 *   <li>{@code setupSessionTtlSeconds}: vida da sessão LIMITADA aberta pelo link de confirmação (só
 *       serve para definir a primeira senha): 30 min.
 *   <li>{@code failureCap} / {@code minDistinctIps} / {@code failureWindowSeconds}: teto POR CONTA
 *       contra ataque distribuído. 20 falhas somadas em 24 h, vindas de no mínimo 3 IPs diferentes:
 *       o dono errando a senha de um IP só nunca dispara (o atraso progressivo por IP + conta cuida
 *       de um IP isolado); um atacante com vários IPs dispara depressa. Disparou, a conta só aceita
 *       login de novo depois de o dono confirmar por e-mail.
 * </ul>
 */
@ConfigurationProperties("api.auth.protection")
public record ProtectionProperties(
    @DefaultValue("1800") int setupSessionTtlSeconds,
    @DefaultValue("20") int failureCap,
    @DefaultValue("3") int minDistinctIps,
    @DefaultValue("86400") long failureWindowSeconds) {

  public ProtectionProperties {
    if (setupSessionTtlSeconds < 60 || failureCap < 1 || failureWindowSeconds < 60) {
      throw new IllegalArgumentException("proteções de auth fora do intervalo aceitável");
    }
    // nunca exigir mais IPs do que falhas (o teto jamais dispararia)
    minDistinctIps = Math.max(1, Math.min(minDistinctIps, failureCap));
  }
}
