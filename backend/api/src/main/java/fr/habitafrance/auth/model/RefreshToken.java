package fr.habitafrance.auth.model;

/** Refresh token em claro (entregue ao cliente uma vez). */
public record RefreshToken(String value) implements OpaqueToken {
  public RefreshToken {
    OpaqueToken.requireText(value);
  }

  @Override
  public String toString() {
    return "RefreshToken[***]";
  }
}
