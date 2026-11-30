package fr.habitafrance.temps_reel.service;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.temps_reel.config.RealtimeProperties;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.SessionRef;
import fr.habitafrance.temps_reel.repository.SessionStatusRepository;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

public final class DefaultStreamService implements StreamService {
  private final EventBus bus;
  private final ConnectionRegistry registry;
  private final SessionStatusRepository sessions;
  private final Clock clock;
  private final RealtimeProperties props;

  public DefaultStreamService(
      EventBus bus,
      ConnectionRegistry registry,
      SessionStatusRepository sessions,
      Clock clock,
      RealtimeProperties props) {
    this.bus = bus;
    this.registry = registry;
    this.sessions = sessions;
    this.clock = clock;
    this.props = props;
  }

  @Override
  public void stream(AuthenticatedPrincipal who, Optional<String> lastEventId, EventSink sink) {
    Instant expiresAt = who.expiresAt();
    if (expiresAt == null || !expiresAt.isAfter(clock.instant())) {
      throw new ApiException(ErrorCode.BAD_JWT); // fail-closed: sem prazo conhecido não há stream
    }
    requireLiveSession(who);
    ConnectionPump pump =
        new ConnectionPump(
            who, props.queueCapacity(), Duration.ofSeconds(props.heartbeatSeconds()), clock);
    try (Lease lease = registry.register(pump);
        Subscription subscription = bus.subscribe(pump, lastEventId.flatMap(EventId::parse))) {
      pump.run(sink, subscription.resume());
    }
  }

  /**
   * Sessão NORMAL ainda válida (a limitada do link de e-mail, a revogada e o usuário banido caem).
   */
  private void requireLiveSession(AuthenticatedPrincipal who) {
    Set<UUID> valid;
    try {
      valid = sessions.stillValid(List.of(new SessionRef(who.sessionId(), who.userId())));
    } catch (RuntimeException e) {
      throw new ApiException(
          ErrorCode.UNEXPECTED_FAILURE, 503); // banco indisponível: o cliente tenta de novo
    }
    if (!valid.contains(who.sessionId())) {
      throw new ApiException(ErrorCode.SESSION_NOT_FOUND, 401);
    }
  }
}
