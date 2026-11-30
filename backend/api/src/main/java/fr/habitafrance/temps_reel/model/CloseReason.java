package fr.habitafrance.temps_reel.model;

/** Por que o SERVIDOR encerra o stream. */
public enum CloseReason {
  TOKEN_EXPIRED("token_expired"),
  SESSION_ENDED("session_ended"),
  SERVER_SHUTDOWN("server_shutdown");

  private final String code;

  CloseReason(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }
}
