package fr.habitafrance.temps_reel.controller;

import fr.habitafrance.temps_reel.model.Frame;
import fr.habitafrance.temps_reel.service.EventSink;
import fr.habitafrance.temps_reel.service.SinkClosedException;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/**
 * Adapta a resposta HTTP ao destino dos quadros. Os cabeçalhos do SSE só são fixados no PRIMEIRO
 * quadro: se a admissão falhar antes, o erro sai como JSON normal (problem+json), sem stream.
 */
final class ServletEventSink implements EventSink {
  private final HttpServletResponse response;
  private OutputStream out;

  ServletEventSink(HttpServletResponse response) {
    this.response = response;
  }

  @Override
  public void send(Frame frame) {
    try {
      if (out == null) {
        response.setStatus(HttpServletResponse.SC_OK);
        response.setContentType("text/event-stream");
        response.setCharacterEncoding(StandardCharsets.UTF_8.name());
        response.setHeader("Cache-Control", "no-store");
        response.setHeader("X-Accel-Buffering", "no"); // nginx: sem buffer neste stream
        out = response.getOutputStream();
      }
      out.write(frame.toWire().getBytes(StandardCharsets.UTF_8));
      out.flush();
    } catch (IOException e) {
      throw new SinkClosedException();
    }
  }
}
