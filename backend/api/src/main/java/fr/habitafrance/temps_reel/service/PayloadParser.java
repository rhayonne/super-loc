package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.Audience;
import fr.habitafrance.temps_reel.model.Entite;
import fr.habitafrance.temps_reel.model.Operation;
import fr.habitafrance.temps_reel.model.RealtimeEvent;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.regex.Pattern;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Lê o payload do NOTIFY (que o gatilho montou) com rigor: o que fugir do contrato é descartado,
 * nunca « consertado ». Chaves desconhecidas são ignoradas (não chegam ao evento).
 */
public final class PayloadParser {
  private static final int MAX_PAYLOAD = 8000;
  private static final int MAX_AUDIENCE = 16;
  private static final Pattern UUID_FORMAT =
      Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");
  private final JsonMapper mapper = JsonMapper.builder().build();

  public Optional<RealtimeEvent> parse(String payload) {
    if (payload == null || payload.isBlank() || payload.length() > MAX_PAYLOAD) {
      return Optional.empty();
    }
    try {
      JsonNode root = mapper.readTree(payload);
      if (root == null || !root.isObject()) {
        return Optional.empty();
      }
      Optional<Entite> entite = Entite.fromTable(text(root.get("t")));
      Optional<Operation> op = Operation.fromWire(text(root.get("op")));
      JsonNode id = root.get("id");
      Optional<Audience> audience = audience(root.get("to"));
      if (entite.isEmpty()
          || op.isEmpty()
          || audience.isEmpty()
          || id == null
          || !id.isIntegralNumber()
          || !id.canConvertToLong()
          || id.asLong() < 0) {
        return Optional.empty();
      }
      return Optional.of(new RealtimeEvent(entite.get(), op.get(), id.asLong(), audience.get()));
    } catch (RuntimeException e) {
      return Optional.empty();
    }
  }

  private static String text(JsonNode node) {
    return node != null && node.isString() ? node.asString() : null;
  }

  private static Optional<Audience> audience(JsonNode to) {
    if (to == null || !to.isArray() || to.isEmpty() || to.size() > MAX_AUDIENCE) {
      return Optional.empty();
    }
    List<UUID> ids = new ArrayList<>();
    for (JsonNode item : to) {
      String text = text(item);
      if (text == null || !UUID_FORMAT.matcher(text).matches()) {
        return Optional.empty();
      }
      ids.add(UUID.fromString(text));
    }
    return Optional.of(Audience.of(ids));
  }
}
