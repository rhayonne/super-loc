package fr.habitafrance.temps_reel.model;

/** Uma mudança numa das 3 tabelas. É o único quadro com {@code id:} (o cursor do Last-Event-ID). */
public record ChangeFrame(EventId id, ClientEvent event) implements Frame {
  @Override
  public String toWire() {
    return "id: " + id + "\nevent: change\ndata: " + event.json() + "\n\n";
  }
}
