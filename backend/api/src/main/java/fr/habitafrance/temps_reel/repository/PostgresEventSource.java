package fr.habitafrance.temps_reel.repository;

import fr.habitafrance.temps_reel.config.RealtimeProperties;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.concurrent.ThreadLocalRandom;
import org.postgresql.PGConnection;
import org.postgresql.PGNotification;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * UMA conexão dedicada com {@code LISTEN app_realtime}. Cai o banco, a rede ou o backend do
 * Postgres: reconecta com backoff exponencial + jitter, sem derrubar o serviço, e avisa o ouvinte
 * (onGap) para que todo cliente releia — eventos entre a queda e o novo LISTEN não existem mais.
 * Nunca registra o payload (ele leva UUIDs).
 */
public final class PostgresEventSource implements EventSource {
  static final String CHANNEL = "app_realtime";
  private static final Logger LOG = LoggerFactory.getLogger(PostgresEventSource.class);
  private static final int POLL_MILLIS = 1000;

  private final ListenConnectionFactory factory;
  private final RealtimeProperties props;
  private volatile boolean stopping;
  private volatile boolean listening;
  private volatile Connection current;
  private Thread thread;

  public PostgresEventSource(ListenConnectionFactory factory, RealtimeProperties props) {
    this.factory = factory;
    this.props = props;
  }

  @Override
  public synchronized void start(SourceListener listener) {
    if (thread != null) {
      return;
    }
    stopping = false;
    thread = Thread.ofPlatform().daemon().name("realtime-listen").start(() -> loop(listener));
  }

  @Override
  public void stop() {
    Thread t;
    synchronized (this) {
      t = thread;
      thread = null;
    }
    stopping = true;
    closeQuietly(current); // destrava a leitura bloqueada
    if (t != null) {
      t.interrupt();
      try {
        t.join(3_000);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
    }
  }

  @Override
  public boolean listening() {
    return listening;
  }

  private void loop(SourceListener listener) {
    long backoff = props.reconnectMinMillis();
    boolean connectedBefore = false;
    while (!stopping) {
      try (Connection c = factory.open()) {
        current = c;
        try (Statement st = c.createStatement()) {
          st.execute("LISTEN " + CHANNEL);
        }
        if (connectedBefore) {
          listener.onGap();
          LOG.info("escuta do banco restabelecida; clientes vão reler");
        } else {
          LOG.info("escuta do banco ativa");
        }
        connectedBefore = true;
        listening = true;
        backoff = props.reconnectMinMillis();
        listenUntilFailure(c, listener);
      } catch (SQLException | RuntimeException e) {
        if (!stopping) {
          LOG.warn(
              "escuta do banco indisponível ({}); nova tentativa em ~{} ms",
              e.getClass().getSimpleName(),
              backoff);
        }
      } finally {
        listening = false;
        current = null;
      }
      if (!stopping) {
        sleep(jitter(backoff));
        backoff = Math.min(backoff * 2L, props.reconnectMaxMillis());
      }
    }
  }

  private void listenUntilFailure(Connection c, SourceListener listener) throws SQLException {
    PGConnection pg = c.unwrap(PGConnection.class);
    long keepaliveNanos = props.keepaliveSeconds() * 1_000_000_000L;
    long lastKeepalive = System.nanoTime();
    while (!stopping) {
      PGNotification[] batch = pg.getNotifications(POLL_MILLIS);
      if (batch != null) {
        for (PGNotification n : batch) {
          try {
            listener.onPayload(n.getParameter());
          } catch (RuntimeException e) {
            LOG.warn("tratamento de um evento falhou ({})", e.getClass().getSimpleName());
          }
        }
      }
      if (System.nanoTime() - lastKeepalive >= keepaliveNanos) {
        try (Statement st = c.createStatement()) {
          st.execute("select 1"); // conexão meio-aberta estoura aqui (socketTimeout)
        }
        lastKeepalive = System.nanoTime();
      }
    }
  }

  /** Entre 50 % e 100 % do alvo: reconexões de vários processos não se sincronizam. */
  private static long jitter(long target) {
    return target / 2 + ThreadLocalRandom.current().nextLong(target / 2 + 1);
  }

  private void sleep(long millis) {
    try {
      Thread.sleep(millis);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      stopping = true;
    }
  }

  private static void closeQuietly(Connection c) {
    if (c != null) {
      try {
        c.close();
      } catch (SQLException e) {
        // já estava caída
      }
    }
  }
}
