package fr.habitafrance.auth.model;

/** E-mail já existe em app_auth.users (23505 da função create_user). */
public final class EmailAlreadyRegisteredException extends RuntimeException {
  public EmailAlreadyRegisteredException() {
    super("email already registered", null, false, false);
  }
}
