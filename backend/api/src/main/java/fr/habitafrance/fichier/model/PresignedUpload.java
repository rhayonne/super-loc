package fr.habitafrance.fichier.model;

import java.util.Map;

/**
 * URL de PUT já assinada + os cabeçalhos que o cliente DEVE enviar (estão dentro da assinatura).
 */
public record PresignedUpload(String url, Map<String, String> headers) {
  public PresignedUpload {
    headers = Map.copyOf(headers);
  }
}
