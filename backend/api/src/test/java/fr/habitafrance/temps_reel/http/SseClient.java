package fr.habitafrance.temps_reel.http;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.TimeUnit;
import java.util.function.Predicate;

/** Cliente SSE de teste (java.net.http, leitura em fluxo): guarda cada quadro bruto recebido. */
final class SseClient implements AutoCloseable {
  final int status;
  final String contentType;
  final List<String> frames = new CopyOnWriteArrayList<>();
  private final HttpResponse<java.io.InputStream> response;
  private final Thread reader;
  private volatile boolean ended;
  private final String errorBody;

  private SseClient(HttpResponse<java.io.InputStream> response) throws Exception {
    this.response = response;
    this.status = response.statusCode();
    this.contentType = response.headers().firstValue("content-type").orElse("");
    if (status != 200) {
      this.errorBody = new String(response.body().readAllBytes(), StandardCharsets.UTF_8);
      this.reader = null;
      this.ended = true;
      return;
    }
    this.errorBody = "";
    this.reader =
        Thread.ofVirtual()
            .start(
                () -> {
                  try (BufferedReader r =
                      new BufferedReader(
                          new InputStreamReader(response.body(), StandardCharsets.UTF_8))) {
                    StringBuilder cur = new StringBuilder();
                    String line;
                    while ((line = r.readLine()) != null) {
                      if (line.isEmpty()) {
                        if (!cur.isEmpty()) {
                          frames.add(cur.toString());
                          cur.setLength(0);
                        }
                      } else {
                        cur.append(line).append('\n');
                      }
                    }
                  } catch (Exception e) {
                    // conexão encerrada
                  } finally {
                    ended = true;
                  }
                });
  }

  static SseClient open(int port, String bearer, String lastEventId) throws Exception {
    HttpRequest.Builder b =
        HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/realtime/v1/stream"))
            .header("Accept", "text/event-stream")
            .GET();
    if (bearer != null) {
      b.header("Authorization", "Bearer " + bearer);
    }
    if (lastEventId != null) {
      b.header("Last-Event-ID", lastEventId);
    }
    return new SseClient(
        HttpClient.newHttpClient().send(b.build(), HttpResponse.BodyHandlers.ofInputStream()));
  }

  String errorBody() {
    return errorBody;
  }

  boolean ended() {
    return ended;
  }

  /** Espera um quadro que satisfaça o predicado (olhando todos, em ordem). */
  Optional<String> await(Predicate<String> p, Duration timeout) throws InterruptedException {
    long limit = System.nanoTime() + timeout.toNanos();
    do {
      for (String f : frames) {
        if (p.test(f)) {
          return Optional.of(f);
        }
      }
      TimeUnit.MILLISECONDS.sleep(10);
    } while (System.nanoTime() < limit);
    return Optional.empty();
  }

  Optional<String> awaitEvent(String name, Duration timeout) throws InterruptedException {
    return await(f -> f.contains("event: " + name + "\n"), timeout);
  }

  List<String> changes() {
    List<String> out = new ArrayList<>();
    for (String f : frames) {
      if (f.contains("event: change\n")) {
        out.add(f);
      }
    }
    return out;
  }

  boolean awaitEnd(Duration timeout) throws InterruptedException {
    long limit = System.nanoTime() + timeout.toNanos();
    while (!ended && System.nanoTime() < limit) {
      TimeUnit.MILLISECONDS.sleep(10);
    }
    return ended;
  }

  @Override
  public void close() {
    try {
      response.body().close();
    } catch (java.io.IOException e) {
      // já fechada
    }
  }
}
