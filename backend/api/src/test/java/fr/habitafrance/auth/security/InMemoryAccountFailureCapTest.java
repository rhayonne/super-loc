package fr.habitafrance.auth.security;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.config.ProtectionProperties;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;

/**
 * E4c / decisão 3: teto POR CONTA contra ataque distribuído. Conta pela string do e-mail (exista a
 * conta ou não: nenhum oráculo de existência), soma falhas de IPs DIFERENTES na janela e só dispara
 * com no mínimo N IPs distintos (o erro de digitação do dono, de um IP só, nunca dispara).
 */
class InMemoryAccountFailureCapTest {
  /** Relógio ajustável. */
  static final class Tempo extends Clock {
    Instant agora = Instant.parse("2026-11-30T10:00:00Z");

    void avanca(Duration d) {
      agora = agora.plus(d);
    }

    @Override
    public ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public Clock withZone(ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return agora;
    }
  }

  private final Tempo tempo = new Tempo();
  // teto 5 falhas, no mínimo 3 IPs distintos, janela 24 h
  private final ProtectionProperties props = new ProtectionProperties(1800, 5, 3, 86_400);

  private InMemoryAccountFailureCap cap() {
    return new InMemoryAccountFailureCap(tempo, props, 50_000);
  }

  @Test
  void abaixo_do_teto_nada_acontece() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 4; i++) {
      assertThat(c.recordFailure("dono@example.fr", "10.0.0." + i)).isFalse();
    }
    assertThat(c.isChallenged("dono@example.fr")).isFalse();
  }

  @Test
  void falhas_de_ips_diferentes_somadas_disparam_o_desafio_uma_unica_vez() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 4; i++) {
      assertThat(c.recordFailure("dono@example.fr", "10.0.0." + i)).isFalse();
    }
    assertThat(c.recordFailure("dono@example.fr", "10.0.0.9")).as("5ª falha, 5 IPs").isTrue();
    assertThat(c.isChallenged("dono@example.fr")).isTrue();
    // depois de disparado, mais falhas não disparam de novo (um e-mail só)
    assertThat(c.recordFailure("dono@example.fr", "10.0.0.10")).isFalse();
    assertThat(c.isChallenged("dono@example.fr")).isTrue();
  }

  @Test
  void um_ip_so_nunca_dispara_nem_com_muitas_falhas_isso_e_do_atraso_progressivo() {
    // (a inundação de um IP não expulsa o registro dos outros: um registro por IP)
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 200; i++) {
      assertThat(c.recordFailure("dono@example.fr", "10.0.0.1")).isFalse();
    }
    assertThat(c.isChallenged("dono@example.fr")).isFalse();
    // dois IPs ainda não bastam (mínimo 3)
    c.recordFailure("dono@example.fr", "10.0.0.2");
    assertThat(c.isChallenged("dono@example.fr")).isFalse();
    // o 3º IP distinto fecha as duas condições (já há mais de 5 falhas somadas)
    assertThat(c.recordFailure("dono@example.fr", "10.0.0.3")).isTrue();
  }

  @Test
  void a_chave_e_o_texto_do_e_mail_normalizado_exista_a_conta_ou_nao() {
    InMemoryAccountFailureCap c = cap();
    c.recordFailure("  Dono@Example.FR ", "1.1.1.1");
    c.recordFailure("dono@example.fr", "1.1.1.2");
    c.recordFailure("DONO@example.fr", "1.1.1.3");
    c.recordFailure("dono@example.fr", "1.1.1.4");
    assertThat(c.recordFailure("dono@example.fr ", "1.1.1.5")).isTrue();
    assertThat(c.isChallenged("DONO@EXAMPLE.FR")).isTrue();
    assertThat(c.isChallenged("outro@example.fr")).as("contas isoladas").isFalse();
  }

  @Test
  void falhas_fora_da_janela_de_24h_sao_esquecidas() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 4; i++) {
      c.recordFailure("dono@example.fr", "10.0.0." + i);
    }
    tempo.avanca(Duration.ofHours(25));
    assertThat(c.recordFailure("dono@example.fr", "10.0.0.9"))
        .as("as 4 antigas expiraram")
        .isFalse();
    assertThat(c.isChallenged("dono@example.fr")).isFalse();
  }

  @Test
  void clear_devolve_a_conta_ao_normal_e_zera_a_contagem() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 5; i++) {
      c.recordFailure("dono@example.fr", "10.0.0." + i);
    }
    assertThat(c.isChallenged("dono@example.fr")).isTrue();
    c.clear(" DONO@example.fr");
    assertThat(c.isChallenged("dono@example.fr")).isFalse();
    assertThat(c.recordFailure("dono@example.fr", "10.0.0.50")).as("contagem recomeça").isFalse();
    c.clear("nunca-visto@example.fr"); // não falha
  }

  @Test
  void o_desafio_nao_expira_com_o_tempo_so_o_dono_o_desfaz() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 5; i++) {
      c.recordFailure("dono@example.fr", "10.0.0." + i);
    }
    tempo.avanca(Duration.ofDays(30));
    assertThat(c.isChallenged("dono@example.fr")).isTrue();
  }

  @Test
  void memoria_limitada_no_teto_descarta_esquecidos_e_depois_deixa_passar_sem_registrar() {
    InMemoryAccountFailureCap c = new InMemoryAccountFailureCap(tempo, props, 2);
    c.recordFailure("a@example.fr", "1.1.1.1");
    c.recordFailure("b@example.fr", "1.1.1.1");
    // cheio de ativos: o 3º não é registrado (fail-open consciente) e nunca dispara
    for (int i = 0; i < 10; i++) {
      assertThat(c.recordFailure("c@example.fr", "2.2.2." + i)).isFalse();
    }
    assertThat(c.isChallenged("c@example.fr")).isFalse();
    // passada a janela, os esquecidos saem e o novo entra
    tempo.avanca(Duration.ofHours(25));
    c.recordFailure("c@example.fr", "3.3.3.3");
    for (int i = 0; i < 4; i++) {
      c.recordFailure("c@example.fr", "3.3.4." + i);
    }
    assertThat(c.isChallenged("c@example.fr")).isTrue();
  }

  @Test
  void historico_por_conta_e_limitado_e_chave_enorme_ou_nula_nao_quebra() {
    InMemoryAccountFailureCap c = cap();
    for (int i = 0; i < 1000; i++) {
      c.recordFailure(
          "x@example.fr", "10.0.0.1"); // 1 IP: nunca dispara, memória não cresce sem limite
    }
    assertThat(c.trackedEntries("x@example.fr"))
        .as("1 registro por IP, não por falha")
        .isEqualTo(1);
    for (int i = 0; i < 4; i++) {
      c.recordFailure("z@example.fr", "10.0.1." + i);
    }
    assertThat(c.trackedEntries("z@example.fr")).isLessThanOrEqualTo(props.failureCap());
    assertThat(c.trackedEntries("ninguem@example.fr")).isZero();
    assertThat(c.recordFailure(null, "1.1.1.1")).isFalse();
    assertThat(c.recordFailure("y".repeat(5000) + "@e.fr", null)).isFalse();
    assertThat(c.isChallenged(null)).isFalse();
    c.reset();
    assertThat(c.isChallenged("x@example.fr")).isFalse();
  }
}
