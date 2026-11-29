package fr.habitafrance.auth.security;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;
import org.springframework.security.crypto.argon2.Argon2PasswordEncoder;

/**
 * argon2id (PHC). Salt 16 B, hash 32 B; m/t/p vêm da configuração e ficam gravados no próprio hash.
 */
final class Argon2Scheme implements HashScheme {
  private final Argon2PasswordEncoder encoder;

  Argon2Scheme(AuthProperties.Password p) {
    this.encoder =
        new Argon2PasswordEncoder(16, 32, p.parallelism(), p.memoryKib(), p.iterations());
  }

  PasswordHash hash(ClearPassword password) {
    return new PasswordHash(encoder.encode(password.value()));
  }

  @Override
  public boolean supports(PasswordHash hash) {
    return hash.isArgon2id();
  }

  @Override
  public boolean matches(ClearPassword password, PasswordHash hash) {
    return encoder.matches(password.value(), hash.value());
  }
}
