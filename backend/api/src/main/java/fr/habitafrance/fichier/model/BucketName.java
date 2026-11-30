package fr.habitafrance.fichier.model;

import java.util.Optional;

/**
 * Buckets lógicos. {@code photos} (leitura pública, só pelo gateway) e {@code documents} (privado)
 * são os dois do contrato com o app; {@code incoming} é o STAGING privado dos uploads (nunca
 * exposto na API).
 */
public enum BucketName {
  PHOTOS("photos", true),
  DOCUMENTS("documents", true),
  INCOMING("incoming", false);

  private final String id;
  private final boolean exposed;

  BucketName(String id, boolean exposed) {
    this.id = id;
    this.exposed = exposed;
  }

  public String id() {
    return id;
  }

  /** Bucket citado numa rota da API: o staging nunca é endereçável por clientes. */
  public static Optional<BucketName> fromApiId(String id) {
    for (BucketName b : values()) {
      if (b.exposed && b.id.equals(id)) {
        return Optional.of(b);
      }
    }
    return Optional.empty();
  }
}
