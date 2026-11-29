package fr.habitafrance.shared.ratelimit;

/**
 * Porta do limitador de taxa (hoje em memória; trocável por Redis se houver mais de 1 instância).
 */
public interface RateLimiter {
  RateDecision tryAcquire(String bucket, String key, RateRule rule);

  /** Zera os contadores (uso em testes). */
  void reset();
}
