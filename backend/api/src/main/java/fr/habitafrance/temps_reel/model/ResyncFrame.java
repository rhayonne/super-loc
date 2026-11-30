package fr.habitafrance.temps_reel.model;

/** Eventos foram perdidos: o cliente relê tudo. Sem {@code id:} para não mover o cursor. */
public record ResyncFrame(ResyncReason reason) implements Frame {
  @Override
  public String toWire() {
    return "event: resync\ndata: {\"reason\":\"" + reason.code() + "\"}\n\n";
  }
}
