package fr.habitafrance.auth.model;

import java.util.Optional;

/**
 * Como a sessão nasceu (coluna sessions.origin). Define, p.ex., se /password/change dispensa a
 * senha atual.
 */
public enum SessionOrigin {
  PASSWORD("password"),
  SIGNUP("signup"),
  INVITE("invite"),
  RECOVERY("recovery"),
  CONFIRMATION("confirmation");

  private final String code;

  SessionOrigin(String code) {
    this.code = code;
  }

  public String code() {
    return code;
  }

  /** Sessões nascidas de um link de e-mail (convite/recovery) podem trocar a senha sem a atual. */
  public boolean isFromEmailLink() {
    return this == INVITE || this == RECOVERY;
  }

  public static Optional<SessionOrigin> fromCode(String code) {
    for (SessionOrigin o : values()) {
      if (o.code.equals(code)) {
        return Optional.of(o);
      }
    }
    return Optional.empty();
  }

  public static SessionOrigin from(TokenKind kind) {
    return switch (kind) {
      case INVITE -> INVITE;
      case RECOVERY -> RECOVERY;
      case CONFIRMATION -> CONFIRMATION;
    };
  }
}
