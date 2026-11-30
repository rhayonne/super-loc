package fr.habitafrance.temps_reel.model;

/** Por que o cliente deve reler tudo (invalidar todo o cache das 3 tabelas). */
public enum ResyncReason {
  OVERFLOW("overflow"),
  SOURCE_LOST("source_lost"),
  CURSOR_EXPIRED("cursor_expired");

  private final String code;

  ResyncReason(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }
}
