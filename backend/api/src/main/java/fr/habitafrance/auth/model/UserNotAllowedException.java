package fr.habitafrance.auth.model;

/** Usuário banido ou apagado (42501 de session_create). */
public final class UserNotAllowedException extends RuntimeException {
  public UserNotAllowedException() {
    super("user not allowed", null, false, false);
  }
}
