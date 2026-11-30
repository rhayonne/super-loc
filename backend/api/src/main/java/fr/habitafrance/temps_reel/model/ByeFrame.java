package fr.habitafrance.temps_reel.model;

/** O servidor vai fechar: o cliente reconecta (com token novo, se o motivo for o vencimento). */
public record ByeFrame(CloseReason reason) implements Frame {
  @Override
  public String toWire() {
    return "event: bye\ndata: {\"reason\":\"" + reason.code() + "\"}\n\n";
  }

  @Override
  public boolean terminal() {
    return true;
  }
}
