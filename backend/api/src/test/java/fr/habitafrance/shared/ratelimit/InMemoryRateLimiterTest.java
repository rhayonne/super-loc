package fr.habitafrance.shared.ratelimit;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

class InMemoryRateLimiterTest {
  private final MutableClock relogio = new MutableClock(Instant.parse("2026-11-29T10:00:00Z"));
  private final InMemoryRateLimiter limiter = new InMemoryRateLimiter(relogio, 100);
  private final RateRule regra = new RateRule(3, Duration.ofMinutes(5));

  @Test
  void permite_ate_o_limite_e_bloqueia_o_seguinte_com_retry_after() {
    for (int i = 0; i < 3; i++) {
      assertThat(limiter.tryAcquire("login", "1.2.3.4", regra).allowed()).isTrue();
    }
    RateDecision d = limiter.tryAcquire("login", "1.2.3.4", regra);
    assertThat(d.allowed()).isFalse();
    assertThat(d.retryAfterSeconds()).isBetween(1L, 300L);
  }

  @Test
  void chaves_e_baldes_sao_independentes() {
    for (int i = 0; i < 3; i++) {
      limiter.tryAcquire("login", "a", regra);
    }
    assertThat(limiter.tryAcquire("login", "b", regra).allowed()).isTrue();
    assertThat(limiter.tryAcquire("refresh", "a", regra).allowed()).isTrue();
  }

  @Test
  void a_janela_expira_e_libera_de_novo() {
    for (int i = 0; i < 4; i++) {
      limiter.tryAcquire("login", "a", regra);
    }
    relogio.advance(Duration.ofMinutes(5).plusSeconds(1));
    assertThat(limiter.tryAcquire("login", "a", regra).allowed()).isTrue();
  }

  @Test
  void reset_zera_tudo_para_os_testes() {
    for (int i = 0; i < 4; i++) {
      limiter.tryAcquire("login", "a", regra);
    }
    limiter.reset();
    assertThat(limiter.tryAcquire("login", "a", regra).allowed()).isTrue();
  }

  @Test
  void memoria_limitada_descarta_expirados_e_continua_funcionando() {
    InMemoryRateLimiter pequeno = new InMemoryRateLimiter(relogio, 10);
    for (int i = 0; i < 10; i++) {
      pequeno.tryAcquire("b", "k" + i, regra);
    }
    relogio.advance(Duration.ofMinutes(6));
    assertThat(pequeno.tryAcquire("b", "novo", regra).allowed()).isTrue();
    assertThat(pequeno.size()).isLessThanOrEqualTo(10);
  }

  @Test
  void com_o_mapa_cheio_de_ativos_nao_cresce_alem_do_teto() {
    InMemoryRateLimiter pequeno = new InMemoryRateLimiter(relogio, 5);
    for (int i = 0; i < 50; i++) {
      pequeno.tryAcquire("b", "k" + i, regra);
    }
    assertThat(pequeno.size()).isLessThanOrEqualTo(5);
  }

  static final class MutableClock extends java.time.Clock {
    private Instant agora;

    MutableClock(Instant inicio) {
      this.agora = inicio;
    }

    void advance(Duration d) {
      agora = agora.plus(d);
    }

    @Override
    public java.time.ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public java.time.Clock withZone(java.time.ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return agora;
    }
  }
}
