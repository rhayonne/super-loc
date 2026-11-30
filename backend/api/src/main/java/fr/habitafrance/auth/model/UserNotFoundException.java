package fr.habitafrance.auth.model;

/** O usuário-alvo de uma operação administrativa não existe (ou já foi apagado). */
public class UserNotFoundException extends RuntimeException {
  public UserNotFoundException() {
    super("usuário não encontrado", null, false, false);
  }
}
