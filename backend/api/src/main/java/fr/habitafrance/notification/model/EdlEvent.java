package fr.habitafrance.notification.model;

import java.util.Optional;

/** Eventos de {@code notify-edl}. */
public enum EdlEvent {
  ACCEPTE("accepte", false),
  ADDITION("addition", false),
  A_SIGNER("a_signer", true),
  BAIL_A_SIGNER("bail_a_signer", true),
  BAIL_SIGNE("bail_signe", true);

  private final String code;
  private final boolean toTenantSide;

  EdlEvent(String code, boolean toTenantSide) {
    this.code = code;
    this.toTenantSide = toTenantSide;
  }

  /** Evento tratado pelo ramo « locataire(s) / outra parte do bail ». */
  public boolean isBailOrSignRequest() {
    return toTenantSide;
  }

  public static Optional<EdlEvent> parse(String code) {
    for (EdlEvent e : values()) {
      if (e.code.equals(code)) {
        return Optional.of(e);
      }
    }
    return Optional.empty();
  }
}
