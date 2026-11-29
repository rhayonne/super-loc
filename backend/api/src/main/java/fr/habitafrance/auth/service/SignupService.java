package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import java.util.Map;

/** POST /signup (cadastro público; confirmação de e-mail desligada, como o ambiente local). */
public interface SignupService {
  IssuedSession signup(
      String email, ClearPassword password, Map<String, String> meta, ClientContext ctx);
}
