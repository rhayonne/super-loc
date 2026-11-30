package fr.habitafrance.temps_reel.model;

import java.util.Optional;

/** Operação que mudou a linha. */
public enum Operation {
  INSERT,
  UPDATE,
  DELETE;

  public static Optional<Operation> fromWire(String name) {
    for (Operation o : values()) {
      if (o.name().equals(name)) {
        return Optional.of(o);
      }
    }
    return Optional.empty();
  }
}
