package fr.habitafrance.auth.model;

import java.util.Locale;
import java.util.Optional;

/** Escopo do logout (?scope=): global | local | others. */
public enum RevokeScope {
  GLOBAL,
  LOCAL,
  OTHERS;

  public String code() {
    return name().toLowerCase(Locale.ROOT);
  }

  public static Optional<RevokeScope> fromCode(String code) {
    if (code == null) {
      return Optional.of(GLOBAL);
    }
    for (RevokeScope s : values()) {
      if (s.code().equals(code)) {
        return Optional.of(s);
      }
    }
    return Optional.empty();
  }
}
