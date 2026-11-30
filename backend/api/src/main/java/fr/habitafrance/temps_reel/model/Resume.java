package fr.habitafrance.temps_reel.model;

/**
 * Como a conexão começou: nova, retomada pelo Last-Event-ID, ou cursor que já não dá para retomar.
 */
public enum Resume {
  FRESH,
  RESUMED,
  LOST;

  public boolean resumed() {
    return this == RESUMED;
  }
}
