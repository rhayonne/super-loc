package fr.habitafrance.auth.model;

import java.util.Arrays;

/** SHA-256 (32 bytes) de um token; é o que o banco guarda. */
public record TokenDigest(byte[] bytes) {
  public TokenDigest {
    if (bytes == null || bytes.length != 32) {
      throw new IllegalArgumentException("digest deve ter 32 bytes");
    }
    bytes = bytes.clone();
  }

  @Override
  public byte[] bytes() {
    return bytes.clone();
  }

  @Override
  public boolean equals(Object o) {
    return o instanceof TokenDigest other && Arrays.equals(bytes, other.bytes);
  }

  @Override
  public int hashCode() {
    return Arrays.hashCode(bytes);
  }

  @Override
  public String toString() {
    return "TokenDigest[***]";
  }
}
