package fr.habitafrance.auth.model;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/**
 * Token opaco (refresh / uso único). Convenção do contrato § 16.2: o banco guarda só o SHA-256 do
 * TEXTO em base64url (UTF-8). O texto nunca é impresso (toString mascarado).
 */
public sealed interface OpaqueToken permits RefreshToken, OneTimeToken {

  String value();

  default TokenDigest digest() {
    try {
      byte[] sha =
          MessageDigest.getInstance("SHA-256").digest(value().getBytes(StandardCharsets.UTF_8));
      return new TokenDigest(sha);
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException("SHA-256 indisponível", e);
    }
  }

  static String requireText(String v) {
    if (v == null || v.isBlank()) {
      throw new IllegalArgumentException("token vazio");
    }
    return v;
  }
}
