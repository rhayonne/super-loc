package fr.habitafrance.auth.model;

/** Token de uso único (convite, recovery, confirmation) em claro: só vai por e-mail. */
public record OneTimeToken(String value) implements OpaqueToken {
  public OneTimeToken {
    OpaqueToken.requireText(value);
  }

  @Override
  public String toString() {
    return "OneTimeToken[***]";
  }
}
