package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.model.SessionRef;
import fr.habitafrance.temps_reel.repository.SessionStatusRepository;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Logout, ban, apagamento da conta e fim da sessão têm de derrubar o stream. Em vez de uma consulta
 * por evento (ou por conexão), UMA consulta em lote a cada rodada confere todas as sessões abertas.
 * Atraso máximo = o período da rodada (configurável).
 */
public final class SessionWatchdog {
  private static final Logger LOG = LoggerFactory.getLogger(SessionWatchdog.class);

  private final ConnectionRegistry registry;
  private final SessionStatusRepository sessions;
  private final int batchSize;

  public SessionWatchdog(
      ConnectionRegistry registry, SessionStatusRepository sessions, int batchSize) {
    this.registry = registry;
    this.sessions = sessions;
    this.batchSize = batchSize;
  }

  /** Uma rodada. Falha do banco não derruba ninguém (as conexões morrem no vencimento do token). */
  public void sweep() {
    Map<SessionRef, List<ConnectionPump>> bySession = new LinkedHashMap<>();
    for (ConnectionPump pump : registry.snapshot()) {
      bySession.computeIfAbsent(pump.sessionRef(), k -> new ArrayList<>()).add(pump);
    }
    List<SessionRef> refs = new ArrayList<>(bySession.keySet());
    for (int from = 0; from < refs.size(); from += batchSize) {
      List<SessionRef> batch = refs.subList(from, Math.min(refs.size(), from + batchSize));
      try {
        Set<UUID> valid = sessions.stillValid(batch);
        for (SessionRef ref : batch) {
          if (!valid.contains(ref.session())) {
            bySession.get(ref).forEach(p -> p.close(CloseReason.SESSION_ENDED));
          }
        }
      } catch (RuntimeException e) {
        LOG.warn("revalidação das sessões falhou ({})", e.getClass().getSimpleName());
      }
    }
  }
}
