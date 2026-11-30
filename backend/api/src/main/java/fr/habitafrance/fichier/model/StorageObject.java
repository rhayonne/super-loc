package fr.habitafrance.fichier.model;

import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Um objeto de negócio (bucket + caminho validado + área). O formato dos caminhos é o que o
 * SERVIDOR gera ({@link UploadDestination}); qualquer outro é recusado, o que também impede o
 * {@code cast ::bigint} da política de EDL de estourar com um id não numérico.
 */
public record StorageObject(BucketName bucket, ObjectPath path, StorageArea area) {
  private static final Pattern EDL_ID = Pattern.compile("[0-9]{1,18}");
  private static final String PUBLIC_CACHE = "public, max-age=31536000, immutable";
  private static final String NO_CACHE = "no-store";
  private static final String PRIVATE_CACHE = "private, max-age=3600";

  public static StorageObject parse(BucketName bucket, String raw) {
    ObjectPath path = ObjectPath.of(raw);
    return new StorageObject(bucket, path, classify(bucket, path));
  }

  private static StorageArea classify(BucketName bucket, ObjectPath path) {
    int n = path.segments().size();
    switch (bucket) {
      case PHOTOS -> {
        if (n >= 3) {
          return StorageArea.PUBLIC_PHOTO;
        }
      }
      case DOCUMENTS -> {
        String first = path.segment(0);
        if (n >= 3 && "signatures".equals(first)) {
          return StorageArea.SIGNATURE;
        }
        if (n >= 3 && "coffre".equals(first)) {
          return StorageArea.COFFRE;
        }
        if (n >= 4 && "etat_de_lieux".equals(first) && EDL_ID.matcher(path.segment(1)).matches()) {
          return StorageArea.EDL_FILE;
        }
      }
      default -> {
        // INCOMING: staging, não é objeto de negócio
      }
    }
    throw new InvalidObjectPathException();
  }

  /** Id do EDL (só para {@link StorageArea#EDL_FILE}). */
  public long edlId() {
    if (area != StorageArea.EDL_FILE) {
      throw new IllegalStateException("não é um arquivo de EDL");
    }
    return Long.parseLong(path.segment(1));
  }

  /** O uid da pasta do dono: 2º segmento (fotos/assinaturas/cofre) ou 4º (EDL). */
  public boolean isOwnedBy(UUID user) {
    int index = area == StorageArea.EDL_FILE ? 3 : 1;
    // EDL sem pasta do dono (etat_de_lieux/{id}/{tipo}/{arquivo}) não tem dono: ninguém o apaga
    if (area == StorageArea.EDL_FILE && path.segments().size() < 5) {
      return false;
    }
    return path.segment(index).equals(user.toString());
  }

  /** Assinatura (a do usuário ou a cópia dentro de um EDL). */
  public boolean isSignature() {
    return area == StorageArea.SIGNATURE
        || (area == StorageArea.EDL_FILE && "signatures".equals(path.segment(2)));
  }

  /** Conteúdo que nunca recebe URL reutilizável nem cache: assinaturas e cofre. */
  public boolean isSensitive() {
    return isSignature() || area == StorageArea.COFFRE;
  }

  /** Cabeçalho {@code Cache-Control} GRAVADO no objeto. */
  public String cacheControl() {
    if (isSensitive()) {
      return NO_CACHE;
    }
    return area == StorageArea.PUBLIC_PHOTO ? PUBLIC_CACHE : PRIVATE_CACHE;
  }
}
