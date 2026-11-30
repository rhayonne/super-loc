package fr.habitafrance.fichier.model;

import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;

/**
 * Conteúdo aberto para leitura em fluxo (nunca carregado inteiro na memória). Quem lê DEVE fechar.
 */
public record StoredFile(InputStream content, long size, String contentType) implements Closeable {
  @Override
  public void close() throws IOException {
    content.close();
  }
}
