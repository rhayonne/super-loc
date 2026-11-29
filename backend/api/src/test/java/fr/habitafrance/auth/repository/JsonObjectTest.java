package fr.habitafrance.auth.repository;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

class JsonObjectTest {
  @Test
  void serializa_mapa_de_strings_com_escape() {
    Map<String, String> m = new LinkedHashMap<>();
    m.put("a", "x\"y\\z\n\t\u0001é");
    m.put("b\"", "ok");
    assertThat(JsonObject.of(m))
        .isEqualTo("{\"a\":\"x\\\"y\\\\z\\n\\t\\u0001é\",\"b\\\"\":\"ok\"}");
  }

  @Test
  void mapa_vazio_ou_nulo_vira_objeto_vazio() {
    assertThat(JsonObject.of(Map.of())).isEqualTo("{}");
    assertThat(JsonObject.of(null)).isEqualTo("{}");
  }
}
