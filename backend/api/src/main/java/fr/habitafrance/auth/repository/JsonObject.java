package fr.habitafrance.auth.repository;

import java.util.Map;

/**
 * Serializa um mapa String->String como objeto JSON (para os parâmetros jsonb das funções do
 * banco).
 */
final class JsonObject {
  private JsonObject() {}

  static String of(Map<String, String> map) {
    if (map == null || map.isEmpty()) {
      return "{}";
    }
    StringBuilder sb = new StringBuilder("{");
    boolean primeiro = true;
    for (Map.Entry<String, String> e : map.entrySet()) {
      if (!primeiro) {
        sb.append(',');
      }
      primeiro = false;
      quote(sb, e.getKey());
      sb.append(':');
      quote(sb, e.getValue());
    }
    return sb.append('}').toString();
  }

  private static void quote(StringBuilder sb, String s) {
    sb.append('"');
    for (int i = 0; i < s.length(); i++) {
      char c = s.charAt(i);
      switch (c) {
        case '"' -> sb.append("\\\"");
        case '\\' -> sb.append("\\\\");
        case '\n' -> sb.append("\\n");
        case '\r' -> sb.append("\\r");
        case '\t' -> sb.append("\\t");
        default -> {
          if (c < 0x20) {
            sb.append(String.format("\\u%04x", (int) c));
          } else {
            sb.append(c);
          }
        }
      }
    }
    sb.append('"');
  }
}
