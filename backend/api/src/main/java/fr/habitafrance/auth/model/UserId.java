package fr.habitafrance.auth.model;

import java.util.UUID;

public record UserId(UUID value) {
  public UserId {
    if (value == null) {
      throw new IllegalArgumentException("id nulo");
    }
  }

  public static UserId of(String texto) {
    return new UserId(UUID.fromString(texto));
  }

  @Override
  public String toString() {
    return value.toString();
  }
}
