package fr.habitafrance.auth.security;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;

/** Estratégia de verificação por formato de hash (polimorfismo em vez de if/switch). */
interface HashScheme {
  boolean supports(PasswordHash hash);

  boolean matches(ClearPassword password, PasswordHash hash);
}
