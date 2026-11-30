package fr.habitafrance.temps_reel.model;

/** Primeiro quadro: a escuta está ativa. {@code resumed=false} => o cliente deve recarregar. */
public record ReadyFrame(Resume resume, int heartbeatSeconds, long expiresAtEpochSeconds)
    implements Frame {
  @Override
  public String toWire() {
    return "retry: 3000\nevent: ready\ndata: {\"resumed\":"
        + resume.resumed()
        + ",\"heartbeat_seconds\":"
        + heartbeatSeconds
        + ",\"expires_at\":"
        + expiresAtEpochSeconds
        + "}\n\n";
  }
}
