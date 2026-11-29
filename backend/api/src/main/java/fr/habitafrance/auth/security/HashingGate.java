package fr.habitafrance.auth.security;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;

/**
 * Limita quantos hashes argon2id rodam ao mesmo tempo (cada um aloca ~19 MiB e muita CPU). Quem não
 * consegue vaga a tempo recebe 429, em vez de estourar a RAM do contêiner.
 */
public final class HashingGate {
  private final Semaphore vagas;
  private final long esperaMs;

  public HashingGate(int concorrencia, long esperaMs) {
    this.vagas = new Semaphore(concorrencia, true);
    this.esperaMs = esperaMs;
  }

  public <T> T run(Supplier<T> tarefa) {
    boolean entrou;
    try {
      entrou = vagas.tryAcquire(esperaMs, TimeUnit.MILLISECONDS);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, 1L);
    }
    if (!entrou) {
      throw new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, 1L);
    }
    try {
      return tarefa.get();
    } finally {
      vagas.release();
    }
  }
}
