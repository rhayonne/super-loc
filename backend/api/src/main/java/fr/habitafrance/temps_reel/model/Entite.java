package fr.habitafrance.temps_reel.model;

import java.util.Optional;

/** As ÚNICAS tabelas acompanhadas em tempo real (nomes do banco, que são também os do app). */
public enum Entite {
  NOTIFICATIONS("Notifications"),
  MESSAGES("Messages"),
  DEMANDES_CONTACT("Demandes_Contact");

  private final String table;

  Entite(String table) {
    this.table = table;
  }

  public String table() {
    return table;
  }

  public static Optional<Entite> fromTable(String name) {
    for (Entite e : values()) {
      if (e.table.equals(name)) {
        return Optional.of(e);
      }
    }
    return Optional.empty();
  }
}
