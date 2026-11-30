package fr.habitafrance.fichier.repository;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

/**
 * Amarra a cópia em Java à fonte: as 11 políticas de {@code storage.objects} (que decidiam quem
 * acessa o quê antes do E8) não podem mudar sem que alguém reabra {@code fichier.service}. Se este
 * teste falha: releia a política nova, atualize o {@code PolicyFileAuthorizer}/seus testes e SÓ
 * ENTÃO o hash abaixo.
 */
class StoragePolicyDriftIT {
  static final String EXPECTED_SHA256 =
      "c8604734eedd4d1fca2aa2bae56ff327c298cbf797cb04807fa2773a2b410142";

  @Test
  void as_politicas_de_storage_objects_continuam_as_que_o_java_copia() throws Exception {
    String url =
        System.getenv().getOrDefault("DB_URL", "jdbc:postgresql://localhost:54422/postgres");
    JdbcClient admin =
        JdbcClient.create(
            new DriverManagerDataSource(url, "postgres", System.getenv("DB_ADMIN_PASSWORD")));
    String canon =
        admin
            .sql(
                "select string_agg(policyname||'|'||cmd||'|'||coalesce(qual,'')||'|'||coalesce(with_check,''), E'\\n' order by policyname) "
                    + "from pg_policies where schemaname='storage' and tablename='objects'")
            .query(String.class)
            .single();
    String sha =
        HexFormat.of()
            .formatHex(
                MessageDigest.getInstance("SHA-256")
                    .digest(canon.getBytes(StandardCharsets.UTF_8)));
    assertThat(sha).isEqualTo(EXPECTED_SHA256);
    assertThat(canon.lines().count() >= 11).isTrue();
  }
}
