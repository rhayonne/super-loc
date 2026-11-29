package fr.habitafrance.shared.model;

import java.util.Locale;
import java.util.regex.Pattern;

/**
 * Objeto-valor: e-mail normalizado (minúsculas, sem espaços). Mesma regra do banco (create_user).
 */
public record Email(String value) {
  private static final Pattern FORMATO = Pattern.compile("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$");
  private static final int MAX = 254;

  public Email {
    if (value == null || value.length() > MAX || !FORMATO.matcher(value).matches()) {
      throw new InvalidEmailException();
    }
  }

  /** Normaliza e valida; lança {@link InvalidEmailException} se inválido. */
  public static Email of(String bruto) {
    if (bruto == null) {
      throw new InvalidEmailException();
    }
    return new Email(bruto.strip().toLowerCase(Locale.ROOT));
  }

  @Override
  public String toString() {
    return "Email[***]";
  }
}
