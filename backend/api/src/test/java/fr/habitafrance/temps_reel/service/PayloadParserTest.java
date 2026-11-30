package fr.habitafrance.temps_reel.service;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.model.Operation;
import fr.habitafrance.temps_reel.model.RealtimeEvent;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class PayloadParserTest {
  private final PayloadParser parser = new PayloadParser();
  private final UUID a = UUID.randomUUID();
  private final UUID b = UUID.randomUUID();

  @Test
  void aceita_o_payload_do_gatilho() {
    Optional<RealtimeEvent> e =
        parser.parse(
            "{\"t\": \"Messages\", \"id\": 11, \"op\": \"UPDATE\", \"to\": [\""
                + a
                + "\", \""
                + b
                + "\"]}");
    assertThat(e).isPresent();
    assertThat(e.get().entite()).isEqualTo(Entite.MESSAGES);
    assertThat(e.get().operation()).isEqualTo(Operation.UPDATE);
    assertThat(e.get().rowId()).isEqualTo(11);
    assertThat(e.get().audience().contains(a)).isTrue();
    assertThat(e.get().audience().contains(b)).isTrue();
  }

  @Test
  void descarta_tudo_que_foge_do_contrato() {
    String ok = "\"t\":\"Messages\",\"id\":1,\"op\":\"INSERT\",\"to\":[\"" + a + "\"]";
    String[] ruins = {
      null,
      "",
      "não é json",
      "[]",
      "\"texto\"",
      "{}",
      "{" + ok.replace("Messages", "Users_Client") + "}",
      "{" + ok.replace("INSERT", "TRUNCATE") + "}",
      "{" + ok.replace("\"id\":1", "\"id\":\"1\"") + "}",
      "{" + ok.replace("\"id\":1", "\"id\":-5") + "}",
      "{" + ok.replace("\"id\":1", "\"id\":1.5") + "}",
      "{" + ok.replace("\"id\":1", "\"id\":null") + "}",
      "{" + ok.replace("\"to\":[\"" + a + "\"]", "\"to\":[]") + "}",
      "{" + ok.replace("\"to\":[\"" + a + "\"]", "\"to\":null") + "}",
      "{" + ok.replace("\"to\":[\"" + a + "\"]", "\"to\":\"" + a + "\"") + "}",
      "{" + ok.replace(a.toString(), "nao-e-uuid") + "}",
      "{" + ok.replace("\"to\":[\"" + a + "\"]", "\"to\":[1]") + "}",
      "{\"t\":\"Messages\",\"id\":1,\"op\":\"INSERT\"}",
      "{" + ok.replace("\"t\":\"Messages\",", "") + "}",
      "x".repeat(8001),
    };
    for (String ruim : ruins) {
      assertThat(parser.parse(ruim))
          .as("«%s»", ruim == null ? null : ruim.substring(0, Math.min(40, ruim.length())))
          .isEmpty();
    }
  }

  @Test
  void audiencia_absurda_e_recusada() {
    StringBuilder to = new StringBuilder();
    for (int i = 0; i < 17; i++) {
      to.append(i == 0 ? "" : ",").append('"').append(UUID.randomUUID()).append('"');
    }
    assertThat(parser.parse("{\"t\":\"Messages\",\"id\":1,\"op\":\"INSERT\",\"to\":[" + to + "]}"))
        .isEmpty();
  }

  @Test
  void chaves_extras_nao_entram_no_evento() {
    Optional<RealtimeEvent> e =
        parser.parse(
            "{\"t\":\"Notifications\",\"id\":1,\"op\":\"INSERT\",\"to\":[\""
                + a
                + "\"],\"body\":\"segredo\"}");
    assertThat(e).isPresent();
    assertThat(e.get().toString()).doesNotContain("segredo");
  }
}
