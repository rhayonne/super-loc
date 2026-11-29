package fr.habitafrance.auth.security;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.service.TokenGenerator;
import java.security.SecureRandom;
import java.util.Base64;
import org.springframework.stereotype.Component;

/** 32 bytes de SecureRandom em base64url sem padding (43 caracteres). */
@Component
public class SecureTokenGenerator implements TokenGenerator {
  private static final int BYTES = 32;
  private final SecureRandom random = new SecureRandom();

  private String next() {
    byte[] b = new byte[BYTES];
    random.nextBytes(b);
    return Base64.getUrlEncoder().withoutPadding().encodeToString(b);
  }

  @Override
  public RefreshToken newRefreshToken() {
    return new RefreshToken(next());
  }

  @Override
  public OneTimeToken newOneTimeToken() {
    return new OneTimeToken(next());
  }

  @Override
  public ClearPassword randomPassword() {
    return new ClearPassword(next());
  }
}
