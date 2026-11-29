package fr.habitafrance.auth.model;

import java.util.UUID;

public record SessionId(UUID value) {
  public SessionId {
    if (value == null) {
      throw new IllegalArgumentException("id nulo");
    }
  }

  public static SessionId of(String texto) {
    return new SessionId(UUID.fromString(texto));
  }

  @Override
  public String toString() {
    return value.toString();
  }
}
