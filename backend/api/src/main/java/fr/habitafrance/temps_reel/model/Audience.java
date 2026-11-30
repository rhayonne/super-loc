package fr.habitafrance.temps_reel.model;

import java.util.Arrays;
import java.util.Collection;
import java.util.Set;
import java.util.UUID;

/**
 * Quem pode ver a linha que mudou (os destinatários que o gatilho do banco calculou). Imutável. O
 * {@code toString} não revela identificadores (nada de UUID em log).
 */
public record Audience(Set<UUID> members) {
  public Audience {
    members = Set.copyOf(members);
  }

  public static Audience of(UUID... ids) {
    return of(Arrays.asList(ids));
  }

  public static Audience of(Collection<UUID> ids) {
    return new Audience(Set.copyOf(ids));
  }

  public boolean contains(UUID user) {
    return user != null && members.contains(user);
  }

  public boolean isEmpty() {
    return members.isEmpty();
  }

  public int size() {
    return members.size();
  }

  @Override
  public String toString() {
    return "Audience[" + members.size() + "]";
  }
}
