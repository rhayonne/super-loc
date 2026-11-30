package fr.habitafrance.fichier.service;

import fr.habitafrance.fichier.config.StorageProperties;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;

/** Dados de teste dos serviços de arquivo. */
final class Fixtures {
  static final String KEY = "k".repeat(48);

  private Fixtures() {}

  static StorageProperties props() {
    return props(120);
  }

  static StorageProperties props(int perMinute) {
    return new StorageProperties(
        KEY,
        "http://garage:3900",
        "http://127.0.0.1:54433",
        "garage",
        "GKtest",
        "secret",
        "photos",
        "documents",
        "incoming",
        300,
        900,
        600,
        perMinute);
  }

  static Clock clockAt(String iso) {
    return Clock.fixed(Instant.parse(iso), ZoneOffset.UTC);
  }
}
