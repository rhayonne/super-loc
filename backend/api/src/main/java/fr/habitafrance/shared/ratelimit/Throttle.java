package fr.habitafrance.shared.ratelimit;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import org.springframework.stereotype.Component;

/** Aplica uma regra do {@link RateLimiter} e transforma a recusa em 429 (com Retry-After). */
@Component
public class Throttle {
  private final RateLimiter limiter;

  public Throttle(RateLimiter limiter) {
    this.limiter = limiter;
  }

  public void check(String bucket, String key, RateRule rule) {
    RateDecision d = limiter.tryAcquire(bucket, key, rule);
    if (!d.allowed()) {
      throw new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, d.retryAfterSeconds());
    }
  }
}
