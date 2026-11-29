package fr.habitafrance.auth.model;

/** Senha em claro: existe só em memória, durante a requisição; nunca vai ao banco nem ao log. */
public record ClearPassword(String value) {
  public ClearPassword {
    if (value == null) {
      throw new IllegalArgumentException("senha nula");
    }
  }

  @Override
  public String toString() {
    return "ClearPassword[***]";
  }
}
