package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.Resume;

/** Assinatura ativa no barramento. Fechar é idempotente. */
public interface Subscription extends AutoCloseable {
  /** Se a conexão retomou o cursor do Last-Event-ID, é nova ou perdeu o cursor. */
  Resume resume();

  @Override
  void close();
}
