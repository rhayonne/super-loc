package fr.habitafrance.audit.model;

import java.util.Optional;

/** Papel de quem assina um EDL/bail. */
public enum SignerRole {
  PROPRIETAIRE("proprietaire"),
  LOCATAIRE("locataire");

  private final String code;

  SignerRole(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }

  public static Optional<SignerRole> parse(String code) {
    for (SignerRole r : values()) {
      if (r.code.equals(code)) {
        return Optional.of(r);
      }
    }
    return Optional.empty();
  }
}
