package fr.habitafrance.compte.model;

import java.util.Optional;

/** Ações de {@code manage-user-auth}. */
public enum AdminAction {
  BAN("ban"),
  UNBAN("unban"),
  SET_PASSWORD("set_password");

  private final String code;

  AdminAction(String code) {
    this.code = code;
  }

  public static Optional<AdminAction> parse(String code) {
    for (AdminAction a : values()) {
      if (a.code.equals(code)) {
        return Optional.of(a);
      }
    }
    return Optional.empty();
  }
}
