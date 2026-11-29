package fr.habitafrance.auth.model;

/** JWT de acesso em claro. */
public record AccessToken(String value) {
  public AccessToken {
    if (value == null || value.isBlank()) {
      throw new IllegalArgumentException("access token vazio");
    }
  }

  @Override
  public String toString() {
    return "AccessToken[***]";
  }
}
