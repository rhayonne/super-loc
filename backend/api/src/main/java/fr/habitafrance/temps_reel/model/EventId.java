package fr.habitafrance.temps_reel.model;

import java.util.Optional;
import java.util.regex.Pattern;

/**
 * Identificador de evento SSE: {@code <época>.<sequência>}. A época muda a cada partida do backend
 * e a cada perda da escuta do banco: um cursor de outra época não pode ser retomado.
 */
public record EventId(String epoch, long sequence) {
  private static final Pattern FORMAT = Pattern.compile("([0-9a-z]{1,16})\\.(\\d{1,18})");

  public static Optional<EventId> parse(String text) {
    if (text == null) {
      return Optional.empty();
    }
    var m = FORMAT.matcher(text);
    if (!m.matches()) {
      return Optional.empty();
    }
    return Optional.of(new EventId(m.group(1), Long.parseLong(m.group(2))));
  }

  @Override
  public String toString() {
    return epoch + "." + sequence;
  }
}
