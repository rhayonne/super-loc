package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;

/** Porta de hash de senha. A senha em claro nunca chega ao banco: só o hash. */
public interface PasswordHasher {
  PasswordHash hash(ClearPassword password);

  /** Nunca lança por hash corrompido: apenas devolve false. */
  boolean matches(ClearPassword password, PasswordHash hash);

  /**
   * Gasta o mesmo tempo de uma verificação real (e-mail inexistente/bloqueado: T14, sem
   * enumeração).
   */
  void burn(ClearPassword password);
}
