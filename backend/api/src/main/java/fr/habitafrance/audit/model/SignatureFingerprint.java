package fr.habitafrance.audit.model;

import fr.habitafrance.edl.model.EdlContext;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.List;

/**
 * Impressão digital (SHA-256 hex) dos dados canônicos do EDL no instante da assinatura. FORMATO
 * IDÊNTICO ao das edge functions (prova já arquivada): campos separados por {@code |}, nulo =
 * vazio, número como o {@code String(Number)} do JavaScript (450.00 -> 450). Não mude sem
 * versionar.
 */
public final class SignatureFingerprint {
  private SignatureFingerprint() {}

  public static String of(String documentType, EdlContext e) {
    List<String> campos =
        List.of(
            documentType,
            Long.toString(e.id()),
            nz(e.typeEdl()),
            nz(e.partie()),
            nz(e.typeBail()),
            e.proprietaireId().toString(),
            e.locataireId().map(Object::toString).orElse(""),
            nz(e.dateEtatLieuxText()),
            numero(e.montantText()),
            nz(e.proprietaireSignatureUrl()),
            nz(e.locataireSignatureUrl()),
            nz(e.proprietaireSignedAtText()),
            nz(e.locataireSignedAtText()));
    return sha256(String.join("|", campos));
  }

  private static String nz(String s) {
    return s == null ? "" : s;
  }

  /** {@code 450.00} -> {@code 450}; {@code 450.50} -> {@code 450.5}; nulo -> vazio. */
  static String numero(String s) {
    if (s == null || s.isBlank()) {
      return "";
    }
    BigDecimal n = new BigDecimal(s).stripTrailingZeros();
    return n.signum() == 0 ? "0" : n.toPlainString();
  }

  private static String sha256(String texto) {
    try {
      byte[] h =
          MessageDigest.getInstance("SHA-256").digest(texto.getBytes(StandardCharsets.UTF_8));
      return HexFormat.of().formatHex(h);
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException("SHA-256 indisponível", e);
    }
  }
}
