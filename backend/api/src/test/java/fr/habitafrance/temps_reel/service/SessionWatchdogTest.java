package fr.habitafrance.temps_reel.service;

import static fr.habitafrance.temps_reel.service.Fakes.who;
import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.service.Fakes.FakeSessions;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class SessionWatchdogTest {
  private final FakeSessions sessions = new FakeSessions();
  private final ConnectionRegistry reg = new ConnectionRegistry(10, 5000);
  private final SessionWatchdog dog = new SessionWatchdog(reg, sessions, 500);

  private ConnectionPump open(UUID user, UUID session) {
    ConnectionPump p =
        new ConnectionPump(
            who(user, session, Instant.now().plusSeconds(60)),
            4,
            Duration.ofSeconds(5),
            Clock.systemUTC());
    reg.register(p);
    return p;
  }

  @Test
  void fecha_so_as_conexoes_cuja_sessao_deixou_de_valer() {
    UUID sBom = UUID.randomUUID();
    UUID sRuim = UUID.randomUUID();
    ConnectionPump bom = open(UUID.randomUUID(), sBom);
    ConnectionPump ruim = open(UUID.randomUUID(), sRuim);
    sessions.valid = r -> !r.session().equals(sRuim);
    dog.sweep();
    assertThat(bom.closing()).isEmpty();
    assertThat(ruim.closing()).contains(CloseReason.SESSION_ENDED);
  }

  @Test
  void duas_abas_da_mesma_sessao_caem_juntas_e_a_consulta_e_unica() {
    UUID user = UUID.randomUUID();
    UUID s = UUID.randomUUID();
    ConnectionPump a = open(user, s);
    ConnectionPump b = open(user, s);
    sessions.valid = r -> false;
    dog.sweep();
    assertThat(a.closing()).contains(CloseReason.SESSION_ENDED);
    assertThat(b.closing()).contains(CloseReason.SESSION_ENDED);
    assertThat(sessions.batches).containsExactly(1);
  }

  @Test
  void consulta_em_lotes() {
    for (int i = 0; i < 1_200; i++) {
      open(UUID.randomUUID(), UUID.randomUUID());
    }
    dog.sweep();
    assertThat(sessions.batches).containsExactlyInAnyOrder(500, 500, 200);
  }

  @Test
  void falha_do_banco_nao_derruba_ninguem_nem_propaga() {
    ConnectionPump p = open(UUID.randomUUID(), UUID.randomUUID());
    sessions.failure = new IllegalStateException("banco fora");
    dog.sweep();
    assertThat(p.closing()).isEmpty();
  }

  @Test
  void sem_conexoes_nao_consulta() {
    dog.sweep();
    assertThat(sessions.batches).isEmpty();
  }
}
