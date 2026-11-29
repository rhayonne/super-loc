package fr.habitafrance.auth.model;

import java.util.regex.Pattern;

/**
 * Hash PHC argon2id ou bcrypt legado ($2a/$2b/$2y). Qualquer outra coisa (ex.: senha em claro) é
 * recusada.
 */
public record PasswordHash(String value) {
  private static final Pattern FORMATO = Pattern.compile("^\\$(argon2id\\$|2[aby]\\$).+");

  public PasswordHash {
    if (value == null || !FORMATO.matcher(value).matches()) {
      throw new IllegalArgumentException("formato de hash não aceito");
    }
  }

  public boolean isArgon2id() {
    return value.startsWith("$argon2id$");
  }

  public boolean isLegacyBcrypt() {
    return !isArgon2id();
  }

  @Override
  public String toString() {
    return "PasswordHash[***]";
  }
}
