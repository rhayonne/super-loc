package fr.habitafrance.temps_reel.model;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class EventIdTest {
  @Test
  void ida_e_volta() {
    EventId id = new EventId("ab12", 7);
    assertThat(id.toString()).isEqualTo("ab12.7");
    assertThat(EventId.parse("ab12.7")).contains(id);
  }

  @Test
  void entrada_malformada_e_ignorada() {
    for (String ruim :
        new String[] {
          null,
          "",
          "semponto",
          "ab12.",
          ".7",
          "ab12.x",
          "ab12.-1",
          "AB12.1",
          "ab 12.1",
          "ab12.1.2",
          "a".repeat(40) + ".1",
          "ab12.99999999999999999999"
        }) {
      assertThat(EventId.parse(ruim)).as("«%s»", ruim).isEmpty();
    }
  }
}
