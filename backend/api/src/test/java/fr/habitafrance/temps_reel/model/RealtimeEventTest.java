package fr.habitafrance.temps_reel.model;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.UUID;
import org.junit.jupiter.api.Test;

class RealtimeEventTest {
  @Test
  void a_visao_do_cliente_nao_carrega_a_audiencia() {
    UUID other = UUID.randomUUID();
    RealtimeEvent e =
        new RealtimeEvent(
            Entite.MESSAGES, Operation.INSERT, 42, Audience.of(UUID.randomUUID(), other));
    ClientEvent c = e.forClient();
    assertThat(c.json()).isEqualTo("{\"table\":\"Messages\",\"op\":\"INSERT\",\"id\":42}");
    assertThat(c.json()).doesNotContain(other.toString());
  }

  @Test
  void recusa_id_negativo_e_audiencia_vazia() {
    assertThatThrownBy(
            () ->
                new RealtimeEvent(
                    Entite.MESSAGES, Operation.INSERT, -1, Audience.of(UUID.randomUUID())))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> new RealtimeEvent(Entite.MESSAGES, Operation.INSERT, 1, Audience.of()))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void entidades_e_operacoes_so_as_conhecidas() {
    assertThat(Entite.fromTable("Notifications")).contains(Entite.NOTIFICATIONS);
    assertThat(Entite.fromTable("Demandes_Contact")).contains(Entite.DEMANDES_CONTACT);
    assertThat(Entite.fromTable("Users_Client")).isEmpty();
    assertThat(Entite.fromTable(null)).isEmpty();
    assertThat(Operation.fromWire("DELETE")).contains(Operation.DELETE);
    assertThat(Operation.fromWire("TRUNCATE")).isEmpty();
    assertThat(Operation.fromWire(null)).isEmpty();
  }
}
