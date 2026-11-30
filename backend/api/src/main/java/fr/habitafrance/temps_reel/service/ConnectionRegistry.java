package fr.habitafrance.temps_reel.service;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.temps_reel.model.CloseReason;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/** Conexões abertas, com teto por usuário e total (a contagem e a admissão são atômicas). */
public final class ConnectionRegistry {
  private static final long RETRY_AFTER_SECONDS = 10;

  private final int maxPerUser;
  private final int maxTotal;
  private final Object lock = new Object();
  private final Map<UUID, Integer> perUser = new HashMap<>();
  private final Set<ConnectionPump> active = new LinkedHashSet<>();

  public ConnectionRegistry(int maxPerUser, int maxTotal) {
    this.maxPerUser = maxPerUser;
    this.maxTotal = maxTotal;
  }

  /**
   * @throws ApiException 429 {@code too_many_streams} se algum teto estourar.
   */
  public Lease register(ConnectionPump pump) {
    synchronized (lock) {
      int mine = perUser.getOrDefault(pump.userId(), 0);
      if (active.size() >= maxTotal || mine >= maxPerUser) {
        throw new ApiException(ErrorCode.TOO_MANY_STREAMS, RETRY_AFTER_SECONDS);
      }
      perUser.put(pump.userId(), mine + 1);
      active.add(pump);
    }
    return new Lease(() -> release(pump));
  }

  private void release(ConnectionPump pump) {
    synchronized (lock) {
      active.remove(pump);
      perUser.computeIfPresent(pump.userId(), (u, n) -> n <= 1 ? null : n - 1);
    }
  }

  public int size() {
    synchronized (lock) {
      return active.size();
    }
  }

  /** Cópia: quem itera não segura o lock das admissões. */
  public List<ConnectionPump> snapshot() {
    synchronized (lock) {
      return new ArrayList<>(active);
    }
  }

  public void closeAll(CloseReason reason) {
    snapshot().forEach(p -> p.close(reason));
  }
}
