package fr.habitafrance.temps_reel.model;

/** Evento interno vindo do banco: o que mudou + a quem interessa. */
public record RealtimeEvent(Entite entite, Operation operation, long rowId, Audience audience) {
  public RealtimeEvent {
    if (rowId < 0) {
      throw new IllegalArgumentException("id negativo");
    }
    if (audience.isEmpty()) {
      throw new IllegalArgumentException("evento sem destinatario nao existe");
    }
  }

  public ClientEvent forClient() {
    return new ClientEvent(entite, operation, rowId);
  }
}
