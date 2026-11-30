package fr.habitafrance.fichier.model;

import java.util.EnumSet;
import java.util.Set;

/**
 * Áreas de armazenamento = os prefixos que as 11 políticas de {@code storage.objects} distinguiam.
 * Cada uma fixa o tamanho máximo e os tipos aceitos (validados no servidor). A autorização de cada
 * área vive em {@code fichier.service} (uma política por área).
 */
public enum StorageArea {
  /** photos/{pasta}/{uid}/{arquivo}: leitura pública, escrita só na própria pasta. */
  PUBLIC_PHOTO(20L * 1024 * 1024, EnumSet.of(FileType.JPEG, FileType.PNG, FileType.WEBP)),
  /** documents/etat_de_lieux/{edlId}/{tipo}/{uid}/{arquivo}: as duas partes do EDL. */
  EDL_FILE(10L * 1024 * 1024, EnumSet.of(FileType.JPEG, FileType.PNG, FileType.WEBP)),
  /** documents/signatures/{uid}/{arquivo}: só o dono. */
  SIGNATURE(2L * 1024 * 1024, EnumSet.of(FileType.PNG)),
  /**
   * documents/coffre/{uid}/{arquivo}: dono + bailleur ligado (F1/F2). 10 485 760 = CHECK do banco.
   */
  COFFRE(10_485_760L, EnumSet.of(FileType.PDF, FileType.JPEG, FileType.PNG));

  private final long maxBytes;
  private final Set<FileType> allowed;

  StorageArea(long maxBytes, Set<FileType> allowed) {
    this.maxBytes = maxBytes;
    this.allowed = allowed;
  }

  public long maxBytes() {
    return maxBytes;
  }

  public boolean allows(FileType type) {
    return allowed.contains(type);
  }
}
