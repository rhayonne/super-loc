package fr.habitafrance.temps_reel.model;

/**
 * Comentário SSE periódico: mantém proxies abertos e revela a queda do cliente (a escrita falha).
 */
public record HeartbeatFrame() implements Frame {
  @Override
  public String toWire() {
    return ": hb\n\n";
  }
}
