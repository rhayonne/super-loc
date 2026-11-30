package fr.habitafrance.fichier.model;

import java.util.Locale;
import java.util.Optional;

/**
 * Tipos de arquivo aceitos (lista fechada) com a ASSINATURA binária conferida no servidor: o {@code
 * Content-Type} declarado não basta (um HTML disfarçado de PNG).
 */
public enum FileType {
  JPEG("image/jpeg", "jpg") {
    @Override
    public boolean matches(byte[] head) {
      return startsWith(head, 0xFF, 0xD8, 0xFF);
    }
  },
  PNG("image/png", "png") {
    @Override
    public boolean matches(byte[] head) {
      return startsWith(head, 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A);
    }
  },
  WEBP("image/webp", "webp") {
    @Override
    public boolean matches(byte[] head) {
      return startsWith(head, 'R', 'I', 'F', 'F')
          && head.length >= 12
          && head[8] == 'W'
          && head[9] == 'E'
          && head[10] == 'B'
          && head[11] == 'P';
    }
  },
  PDF("application/pdf", "pdf") {
    @Override
    public boolean matches(byte[] head) {
      return startsWith(head, '%', 'P', 'D', 'F', '-');
    }
  };

  /** Bytes iniciais lidos para conferir a assinatura (a maior usa 12). */
  public static final int HEAD_BYTES = 16;

  private final String contentType;
  private final String extension;

  FileType(String contentType, String extension) {
    this.contentType = contentType;
    this.extension = extension;
  }

  public String contentType() {
    return contentType;
  }

  public String extension() {
    return extension;
  }

  /** {@code true} se os primeiros bytes têm a assinatura deste tipo. */
  public abstract boolean matches(byte[] head);

  /** Só o tipo MIME canônico, sem parâmetros. */
  public static Optional<FileType> ofContentType(String raw) {
    if (raw == null) {
      return Optional.empty();
    }
    String ct = raw.strip().toLowerCase(Locale.ROOT);
    for (FileType t : values()) {
      if (t.contentType.equals(ct)) {
        return Optional.of(t);
      }
    }
    return Optional.empty();
  }

  private static boolean startsWith(byte[] head, int... prefix) {
    if (head == null || head.length < prefix.length) {
      return false;
    }
    for (int i = 0; i < prefix.length; i++) {
      if ((head[i] & 0xFF) != prefix[i]) {
        return false;
      }
    }
    return true;
  }
}
