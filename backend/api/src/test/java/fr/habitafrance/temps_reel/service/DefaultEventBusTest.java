package fr.habitafrance.temps_reel.service;

import static fr.habitafrance.temps_reel.service.Fakes.event;
import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.Resume;
import fr.habitafrance.temps_reel.service.Fakes.Recorder;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

class DefaultEventBusTest {
  private final AtomicInteger epochs = new AtomicInteger();

  private DefaultEventBus bus(int replay) {
    return new DefaultEventBus(replay, () -> "ep" + epochs.incrementAndGet());
  }

  private final UUID a = UUID.randomUUID();
  private final UUID b = UUID.randomUUID();
  private final UUID c = UUID.randomUUID();

  @Test
  void usuario_nunca_recebe_evento_de_outro() {
    DefaultEventBus bus = bus(100);
    Recorder ra = new Recorder(a);
    Recorder ra2 = new Recorder(a); // 2 abas do mesmo usuario
    Recorder rb = new Recorder(b);
    Recorder rc = new Recorder(c);
    bus.subscribe(ra, Optional.empty());
    bus.subscribe(ra2, Optional.empty());
    bus.subscribe(rb, Optional.empty());
    bus.subscribe(rc, Optional.empty());

    bus.publish(event(Entite.MESSAGES, 1, a)); // so A
    bus.publish(event(Entite.MESSAGES, 2, b, c)); // B e C
    bus.publish(event(Entite.NOTIFICATIONS, 3, c)); // so C

    assertThat(ra.log).containsExactly("change:ep1.1:Messages:1");
    assertThat(ra2.log).containsExactly("change:ep1.1:Messages:1");
    assertThat(rb.log).containsExactly("change:ep1.2:Messages:2");
    assertThat(rc.log).containsExactly("change:ep1.2:Messages:2", "change:ep1.3:Notifications:3");
  }

  @Test
  void evento_para_quem_nao_esta_conectado_nao_vai_a_ninguem() {
    DefaultEventBus bus = bus(100);
    Recorder rb = new Recorder(b);
    bus.subscribe(rb, Optional.empty());
    bus.publish(event(Entite.MESSAGES, 1, a));
    assertThat(rb.log).isEmpty();
  }

  @Test
  void cancelar_a_assinatura_para_a_entrega_e_e_idempotente() {
    DefaultEventBus bus = bus(100);
    Recorder ra = new Recorder(a);
    Subscription s = bus.subscribe(ra, Optional.empty());
    assertThat(bus.subscribers()).isEqualTo(1);
    s.close();
    s.close();
    assertThat(bus.subscribers()).isZero();
    bus.publish(event(Entite.MESSAGES, 1, a));
    assertThat(ra.log).isEmpty();
  }

  @Test
  void assinante_que_explode_nao_impede_os_demais() {
    DefaultEventBus bus = bus(100);
    Subscriber ruim =
        new Recorder(a) {
          @Override
          public void onChange(EventId id, fr.habitafrance.temps_reel.model.ClientEvent e) {
            throw new IllegalStateException("boom");
          }
        };
    Recorder bom = new Recorder(a);
    bus.subscribe(ruim, Optional.empty());
    bus.subscribe(bom, Optional.empty());
    bus.publish(event(Entite.MESSAGES, 1, a));
    assertThat(bom.log).hasSize(1);
  }

  @Test
  void assinante_que_explode_no_resync_nao_impede_os_demais() {
    DefaultEventBus bus = bus(100);
    Subscriber ruim =
        new Recorder(a) {
          @Override
          public void onResync(fr.habitafrance.temps_reel.model.ResyncReason reason) {
            throw new IllegalStateException("boom");
          }
        };
    Recorder bom = new Recorder(b);
    bus.subscribe(ruim, Optional.empty());
    bus.subscribe(bom, Optional.empty());
    bus.sourceLost();
    assertThat(bom.log).containsExactly("resync:source_lost");
  }

  @Test
  void sem_cursor_e_conexao_nova() {
    DefaultEventBus bus = bus(100);
    assertThat(bus.subscribe(new Recorder(a), Optional.empty()).resume()).isEqualTo(Resume.FRESH);
  }

  @Test
  void cursor_valido_repete_so_o_que_o_usuario_pode_ver() {
    DefaultEventBus bus = bus(100);
    bus.publish(event(Entite.MESSAGES, 1, a)); // ep1.1  (A)
    bus.publish(event(Entite.MESSAGES, 2, b)); // ep1.2  (B)  <- A NUNCA pode ve-lo no replay
    bus.publish(event(Entite.NOTIFICATIONS, 3, a)); // ep1.3  (A)
    bus.publish(event(Entite.MESSAGES, 4, a, b)); // ep1.4  (A,B)

    Recorder ra = new Recorder(a);
    Subscription s = bus.subscribe(ra, EventId.parse("ep1.1"));
    assertThat(s.resume()).isEqualTo(Resume.RESUMED);
    assertThat(ra.log).containsExactly("change:ep1.3:Notifications:3", "change:ep1.4:Messages:4");

    Recorder rb = new Recorder(b);
    assertThat(bus.subscribe(rb, EventId.parse("ep1.1")).resume()).isEqualTo(Resume.RESUMED);
    assertThat(rb.log).containsExactly("change:ep1.2:Messages:2", "change:ep1.4:Messages:4");
  }

  @Test
  void cursor_no_fim_retoma_sem_repetir_nada() {
    DefaultEventBus bus = bus(100);
    bus.publish(event(Entite.MESSAGES, 1, a));
    Recorder ra = new Recorder(a);
    assertThat(bus.subscribe(ra, EventId.parse("ep1.1")).resume()).isEqualTo(Resume.RESUMED);
    assertThat(ra.log).isEmpty();
  }

  @Test
  void cursor_que_nao_da_para_retomar_pede_resync() {
    DefaultEventBus bus = bus(3);
    for (int i = 1; i <= 10; i++) {
      bus.publish(event(Entite.MESSAGES, i, a)); // buffer guarda so ep1.8..ep1.10
    }
    for (String cursor : new String[] {"ep1.2", "ep1.6", "outro.9", "ep1.11", "ep1.999"}) {
      Recorder r = new Recorder(a);
      Subscription s = bus.subscribe(r, EventId.parse(cursor));
      assertThat(s.resume()).as(cursor).isEqualTo(Resume.LOST);
      assertThat(r.log).as(cursor).containsExactly("resync:cursor_expired");
    }
    // o limite exato: ep1.7 e o ultimo que ainda permite retomar (ep1.8.. estao no buffer)
    Recorder limite = new Recorder(a);
    assertThat(bus.subscribe(limite, EventId.parse("ep1.7")).resume()).isEqualTo(Resume.RESUMED);
    assertThat(limite.log).hasSize(3);
  }

  @Test
  void buffer_desligado_so_retoma_quando_nada_aconteceu() {
    DefaultEventBus bus = bus(0);
    bus.publish(event(Entite.MESSAGES, 1, a));
    bus.publish(event(Entite.MESSAGES, 2, a));
    Recorder r = new Recorder(a);
    assertThat(bus.subscribe(r, EventId.parse("ep1.1")).resume()).isEqualTo(Resume.LOST);
    assertThat(bus.retained()).isZero();
    assertThat(bus.subscribe(new Recorder(a), EventId.parse("ep1.2")).resume())
        .isEqualTo(Resume.RESUMED);
  }

  @Test
  void fonte_perdida_manda_resync_a_todos_e_invalida_os_cursores() {
    DefaultEventBus bus = bus(100);
    Recorder ra = new Recorder(a);
    Recorder rb = new Recorder(b);
    bus.subscribe(ra, Optional.empty());
    bus.subscribe(rb, Optional.empty());
    bus.publish(event(Entite.MESSAGES, 1, a));

    bus.sourceLost();

    assertThat(ra.log).containsExactly("change:ep1.1:Messages:1", "resync:source_lost");
    assertThat(rb.log).containsExactly("resync:source_lost");
    assertThat(bus.epoch()).isEqualTo("ep2");
    Recorder depois = new Recorder(a);
    assertThat(bus.subscribe(depois, EventId.parse("ep1.1")).resume()).isEqualTo(Resume.LOST);
    assertThat(bus.retained()).isZero();
    // e a vida continua na nova epoca
    bus.publish(event(Entite.MESSAGES, 2, a));
    assertThat(ra.log).contains("change:ep2.1:Messages:2");
  }

  @Test
  void inundacao_mantem_a_memoria_limitada() {
    DefaultEventBus bus = bus(100);
    for (int i = 0; i < 50_000; i++) {
      bus.publish(event(Entite.MESSAGES, i, a));
    }
    assertThat(bus.retained()).isEqualTo(100);
  }
}
