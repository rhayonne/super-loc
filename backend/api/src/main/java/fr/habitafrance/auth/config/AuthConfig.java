package fr.habitafrance.auth.config;

import fr.habitafrance.auth.security.ArgonBcryptPasswordHasher;
import fr.habitafrance.auth.security.InMemoryAccountFailureCap;
import fr.habitafrance.auth.security.JwtAccessTokenService;
import fr.habitafrance.auth.security.ProgressiveLoginDelay;
import fr.habitafrance.auth.service.AccountFailureCap;
import fr.habitafrance.auth.service.LoginDelay;
import fr.habitafrance.auth.service.PasswordHasher;
import fr.habitafrance.shared.security.MinimumLatency;
import java.time.Clock;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Lazy;

@Configuration
public class AuthConfig {

  /**
   * Eager de propósito: valida a configuração (segredo ≥ 64 bytes) na PARTIDA, mesmo com
   * lazy-initialization.
   */
  @Bean
  @Lazy(false)
  PasswordHasher passwordHasher(AuthProperties props) {
    return new ArgonBcryptPasswordHasher(props.password());
  }

  /** Um só objeto cumpre as duas portas (emitir e verificar), com a mesma chave. */
  @Bean
  @Lazy(false)
  JwtAccessTokenService jwtAccessTokenService(AuthProperties props, Clock clock) {
    return new JwtAccessTokenService(props.jwtSecret(), props.jwtExpirySeconds(), clock);
  }

  /** Atraso progressivo do login por (IP + conta): 1 s, 2 s, 4 s... até o teto (padrão 300 s). */
  @Bean
  LoginDelay loginDelay(AuthProperties props, Clock clock) {
    return new ProgressiveLoginDelay(
        clock, props.loginDelayBaseSeconds(), props.loginDelayMaxSeconds(), 50_000);
  }

  /**
   * Teto de falhas por conta (ataque distribuído). Memória limitada: 20 000 contas rastreadas;
   * acima disso, fail-open consciente (ver a classe).
   */
  @Bean
  AccountFailureCap accountFailureCap(Clock clock, ProtectionProperties props) {
    return new InMemoryAccountFailureCap(clock, props, 20_000);
  }

  /** Piso de latência do /recover (padrão 40 ms: acima do custo do caminho "conta existe"). */
  @Bean("recoveryLatency")
  MinimumLatency recoveryLatency(@Value("${api.auth.recover-min-millis:40}") long millis) {
    return new MinimumLatency(millis);
  }

  /**
   * Piso de latência do /signup: cadastro novo e e-mail já existente gastam o mesmo tempo (resposta
   * neutra: nada a distinguir nem pelo relógio). Acima do custo do caminho mais lento (hash + 2
   * chamadas ao banco).
   */
  @Bean("signupLatency")
  MinimumLatency signupLatency(@Value("${api.auth.signup-min-millis:120}") long millis) {
    return new MinimumLatency(millis);
  }
}
