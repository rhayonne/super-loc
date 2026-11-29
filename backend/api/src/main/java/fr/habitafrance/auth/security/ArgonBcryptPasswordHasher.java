package fr.habitafrance.auth.security;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.service.PasswordHasher;
import java.util.List;

/**
 * Gera argon2id; verifica argon2id e bcrypt legado. Um hash fictício real é calculado na partida e
 * usado por {@link #burn}, para que "e-mail inexistente" gaste o mesmo tempo de "senha errada".
 */
public class ArgonBcryptPasswordHasher implements PasswordHasher {
  private final Argon2Scheme argon2;
  private final List<HashScheme> schemes;
  private final HashingGate gate;
  private final PasswordHash dummy;

  public ArgonBcryptPasswordHasher(AuthProperties.Password params) {
    this(new Argon2Scheme(params), new HashingGate(params.concurrency(), params.queueTimeoutMs()));
  }

  private ArgonBcryptPasswordHasher(Argon2Scheme argon2, HashingGate gate) {
    this(argon2, List.of(argon2, new BcryptScheme()), gate);
  }

  /** Para testes: permite injetar estratégias (ex.: uma que lança). */
  ArgonBcryptPasswordHasher(Argon2Scheme argon2, List<HashScheme> schemes, HashingGate gate) {
    this.argon2 = argon2;
    this.schemes = schemes;
    this.gate = gate;
    this.dummy = argon2.hash(new ClearPassword("dummy-password-for-timing-equalisation"));
  }

  @Override
  public PasswordHash hash(ClearPassword password) {
    return gate.run(() -> argon2.hash(password));
  }

  @Override
  public boolean matches(ClearPassword password, PasswordHash hash) {
    return gate.run(
        () -> {
          try {
            return schemes.stream()
                .filter(s -> s.supports(hash))
                .findFirst()
                .map(s -> s.matches(password, hash))
                .orElse(false);
          } catch (RuntimeException e) {
            return false; // hash corrompido: recusa, não vira 500
          }
        });
  }

  @Override
  public void burn(ClearPassword password) {
    matches(password, dummy);
  }
}
