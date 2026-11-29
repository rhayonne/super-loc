package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.PasswordHash;
import java.util.UUID;

/** Dados comuns dos testes de integração (sandbox Postgres, papel app_api). */
final class PostgresIT {
  /**
   * Hash argon2id sintético válido para o CHECK do banco (não corresponde a nenhuma senha real).
   */
  static final PasswordHash HASH =
      new PasswordHash(
          "$argon2id$v=19$m=19456,t=4,p=1$c2FsdHNhbHRzYWx0$aGFzaGhhc2hoYXNoaGFzaGhhc2hoYXNoaGFzaGhhc2g");

  private PostgresIT() {}

  static String emailUnico() {
    return "it-" + UUID.randomUUID() + "@example.fr";
  }
}
