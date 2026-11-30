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

  /**
   * Sessão LIMITADA ao escopo « definir a senha »: só prova que o dono do e-mail abriu o link. Não
   * vale para o PostgREST nem para as rotas do backend (session_valid a recusa); vale para GET
   * /user, logout e POST /password/set.
   */
  public boolean isSetupOnly() {
    return this == CONFIRMATION;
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
      case LOGIN_UNLOCK -> PASSWORD; // link da caixa de e-mail desfaz o desafio: sessão normal
    };
  }
}
