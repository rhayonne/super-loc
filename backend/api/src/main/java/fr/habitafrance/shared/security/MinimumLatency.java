package fr.habitafrance.shared.security;

import java.util.concurrent.locks.LockSupport;

/**
 * Piso de latência: respostas que não podem revelar "a conta existe" (recover) esperam até
 * completar um tempo mínimo, contado desde o início. Em thread virtual a espera é barata.
 */
public class MinimumLatency {
  private final long minNanos;

  public MinimumLatency(long minMillis) {
    this.minNanos = Math.max(0, minMillis) * 1_000_000L;
  }

  public void await(long startNanos) {
    long restante = minNanos - (System.nanoTime() - startNanos);
    while (restante > 0) {
      LockSupport.parkNanos(restante);
      restante = minNanos - (System.nanoTime() - startNanos);
    }
  }
}
