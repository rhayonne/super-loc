package fr.habitafrance.auth.model;

import java.util.ArrayList;
import java.util.List;

/** Política de senha: 8 a 128 caracteres (mesmo mínimo do app: PasswordRules.dart). */
public final class PasswordRules {
  public static final int MIN = 8;
  public static final int MAX = 128;

  private PasswordRules() {}

  /** Motivos da recusa (códigos do GoTrue: "length"); vazio = aceita. */
  public static List<String> violations(ClearPassword senha) {
    List<String> motivos = new ArrayList<>();
    int n = senha.value().length();
    if (n < MIN || n > MAX) {
      motivos.add("length");
    }
    return motivos;
  }
}
