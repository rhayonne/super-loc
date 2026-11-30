package fr.habitafrance.fichier.model;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Chave de objeto VALIDADA: segmentos separados por {@code /}, cada um começando por letra, dígito
 * ou {@code _} e só com {@code [A-Za-z0-9._-]}. Sem {@code .}/{@code ..}, sem segmento vazio, sem
 * barra inicial/final, sem espaço, sem acento, sem NUL: nenhum caminho que atravesse pastas passa
 * daqui.
 */
public record ObjectPath(String value) {
  private static final int MAX_LENGTH = 512;
  private static final Pattern SEGMENT = Pattern.compile("[A-Za-z0-9_][A-Za-z0-9._-]{0,127}");

  public ObjectPath {
    if (value == null || value.isEmpty() || value.length() > MAX_LENGTH) {
      throw new InvalidObjectPathException();
    }
    for (String seg : value.split("/", -1)) {
      if (!SEGMENT.matcher(seg).matches()) {
        throw new InvalidObjectPathException();
      }
    }
  }

  public static ObjectPath of(String raw) {
    return new ObjectPath(raw);
  }

  public List<String> segments() {
    return Arrays.asList(value.split("/"));
  }

  public String segment(int index) {
    return segments().get(index);
  }

  @Override
  public String toString() {
    return value;
  }
}
