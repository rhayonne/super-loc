package fr.habitafrance.shared.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.shared.error.ApiException;
import java.time.Clock;
import java.time.Duration;
import org.junit.jupiter.api.Test;

class ThrottleTest {
  @Test
  void dentro_do_limite_passa_e_acima_vira_429_com_retry_after() {
    Throttle t = new Throttle(new InMemoryRateLimiter(Clock.systemUTC(), 100));
    RateRule regra = new RateRule(2, Duration.ofMinutes(1));
    assertThatCode(
            () -> {
              t.check("b", "k", regra);
              t.check("b", "k", regra);
            })
        .doesNotThrowAnyException();
    assertThatThrownBy(() -> t.check("b", "k", regra))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(429);
              assertThat(e.retryAfterSeconds()).isPresent();
            });
    assertThatCode(() -> t.check("b", "outra-chave", regra)).doesNotThrowAnyException();
  }
}
