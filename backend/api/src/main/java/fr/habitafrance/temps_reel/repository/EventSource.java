package fr.habitafrance.temps_reel.repository;

/** Origem dos eventos de mudança (hoje: LISTEN/NOTIFY do Postgres). */
public interface EventSource {
  /** Começa a escutar (idempotente). Nunca lança: se o banco está fora, tenta de novo sozinha. */
  void start(SourceListener listener);

  /** Para e libera a conexão (idempotente). */
  void stop();

  /** A conexão de escuta está de pé agora. */
  boolean listening();
}
