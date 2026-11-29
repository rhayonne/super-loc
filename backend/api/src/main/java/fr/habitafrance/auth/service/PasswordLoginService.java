package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;

/** POST /token?grant_type=password. */
public interface PasswordLoginService {
  /**
   * Resposta idêntica ({@code invalid_credentials}) para e-mail inexistente, senha errada, banido
   * ou bloqueado.
   */
  IssuedSession login(String email, ClearPassword password, ClientContext ctx);
}
