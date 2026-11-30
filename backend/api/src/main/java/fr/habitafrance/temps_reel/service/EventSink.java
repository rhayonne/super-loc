package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.Frame;

/**
 * Para onde vão os quadros (o controller adapta a resposta HTTP). Bloqueante; só uma thread
 * escreve.
 */
public interface EventSink {
  /**
   * @throws SinkClosedException se o cliente foi embora.
   */
  void send(Frame frame);
}
