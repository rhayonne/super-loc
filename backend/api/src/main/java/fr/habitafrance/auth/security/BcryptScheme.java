package fr.habitafrance.auth.security;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

/** bcrypt legado ($2a$10$ do dump do GoTrue): só verifica; nunca gera. */
final class BcryptScheme implements HashScheme {
  private final BCryptPasswordEncoder encoder = new BCryptPasswordEncoder(10);

  @Override
  public boolean supports(PasswordHash hash) {
    return hash.isLegacyBcrypt();
  }

  @Override
  public boolean matches(ClearPassword password, PasswordHash hash) {
    return encoder.matches(password.value(), hash.value());
  }
}
