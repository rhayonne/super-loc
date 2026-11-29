package fr.habitafrance.auth.model;

import java.util.Optional;

/** Tipo de token de uso único (coluna one_time_tokens.kind). */
public enum TokenKind {
  INVITE("invite"),
  RECOVERY("recovery"),
  CONFIRMATION("confirmation");

  private final String code;

  TokenKind(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }

  public static Optional<TokenKind> fromCode(String code) {
    for (TokenKind k : values()) {
      if (k.code.equals(code)) {
        return Optional.of(k);
      }
    }
    return Optional.empty();
  }
}
