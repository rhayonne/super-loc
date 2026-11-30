package fr.habitafrance.shared.repository;

import java.util.Collection;
import java.util.UUID;
import java.util.stream.Collectors;

/** Literal Postgres de {@code uuid[]} (os UUID são tipados: nenhuma injeção possível). */
public final class UuidArrays {
  private UuidArrays() {}

  public static String literal(Collection<UUID> ids) {
    return ids.stream().map(UUID::toString).collect(Collectors.joining(",", "{", "}"));
  }
}
