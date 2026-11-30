package fr.habitafrance.temps_reel.service;

import java.util.concurrent.atomic.AtomicBoolean;

/** Vaga de conexão. Fechar duas vezes devolve a vaga uma vez só (nunca a de outro). */
public final class Lease implements AutoCloseable {
  private final Runnable release;
  private final AtomicBoolean released = new AtomicBoolean();

  Lease(Runnable release) {
    this.release = release;
  }

  @Override
  public void close() {
    if (released.compareAndSet(false, true)) {
      release.run();
    }
  }
}
