package fr.habitafrance;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;

/** Registra medições dos testes (tempos) em target/medicoes.txt, para citar no relatório. */
public final class Medicao {
  private Medicao() {}

  public static synchronized void registra(String linha) {
    try {
      Path p = Path.of("target", "medicoes.txt");
      Files.writeString(
          p, linha + System.lineSeparator(), StandardOpenOption.CREATE, StandardOpenOption.APPEND);
    } catch (IOException e) {
      throw new IllegalStateException(e);
    }
  }
}
