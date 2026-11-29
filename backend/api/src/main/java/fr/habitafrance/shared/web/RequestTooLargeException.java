package fr.habitafrance.shared.web;

import java.io.IOException;

/** Corpo acima do limite (lido em fluxo, sem Content-Length confiável). */
public class RequestTooLargeException extends IOException {
  public RequestTooLargeException() {
    super("request too large");
  }
}
