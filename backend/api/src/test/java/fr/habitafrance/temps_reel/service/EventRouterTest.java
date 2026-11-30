package fr.habitafrance.temps_reel.service;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.temps_reel.service.Fakes.Recorder;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class EventRouterTest {
  private final DefaultEventBus bus = new DefaultEventBus(10, () -> "e");
  private final EventRouter router = new EventRouter(new PayloadParser(), bus);
  private final UUID a = UUID.randomUUID();
  private final UUID b = UUID.randomUUID();

  @Test
  void payload_valido_vai_so_ao_destinatario() {
    Recorder ra = new Recorder(a);
    Recorder rb = new Recorder(b);
    bus.subscribe(ra, Optional.empty());
    bus.subscribe(rb, Optional.empty());
    router.onPayload("{\"t\":\"Messages\",\"id\":5,\"op\":\"INSERT\",\"to\":[\"" + a + "\"]}");
    assertThat(ra.log).containsExactly("change:e.1:Messages:5");
    assertThat(rb.log).isEmpty();
  }

  @Test
  void payload_invalido_e_ignorado_sem_excecao() {
    Recorder ra = new Recorder(a);
    bus.subscribe(ra, Optional.empty());
    router.onPayload("lixo");
    router.onPayload(null);
    router.onPayload("{\"t\":\"Messages\",\"id\":5,\"op\":\"INSERT\",\"to\":[]}");
    assertThat(ra.log).isEmpty();
    assertThat(router.dropped()).isEqualTo(3);
  }

  @Test
  void lacuna_da_escuta_vira_resync_para_todos() {
    Recorder ra = new Recorder(a);
    bus.subscribe(ra, Optional.empty());
    router.onGap();
    assertThat(ra.log).containsExactly("resync:source_lost");
  }
}
