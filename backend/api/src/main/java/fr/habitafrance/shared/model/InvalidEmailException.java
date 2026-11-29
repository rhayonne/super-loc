package fr.habitafrance.shared.model;

/** E-mail com formato inválido (não carrega o valor: pode ser dado pessoal). */
public final class InvalidEmailException extends IllegalArgumentException {
  public InvalidEmailException() {
    super("invalid email");
  }
}
