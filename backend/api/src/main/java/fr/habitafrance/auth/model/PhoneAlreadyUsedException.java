package fr.habitafrance.auth.model;

/** Telefone já usado por outro locataire ativo (gatilho de Users_Client, mesmo errcode 23505). */
public final class PhoneAlreadyUsedException extends RuntimeException {
  public PhoneAlreadyUsedException() {
    super("phone already used", null, false, false);
  }
}
