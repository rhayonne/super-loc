package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.repository.SourceListener;
import java.util.concurrent.atomic.AtomicLong;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/** Liga a escuta do banco ao barramento: payload cru -> evento validado -> publicação. */
public final class EventRouter implements SourceListener {
  private static final Logger LOG = LoggerFactory.getLogger(EventRouter.class);

  private final PayloadParser parser;
  private final EventBus bus;
  private final AtomicLong dropped = new AtomicLong();

  public EventRouter(PayloadParser parser, EventBus bus) {
    this.parser = parser;
    this.bus = bus;
  }

  @Override
  public void onPayload(String payload) {
    parser
        .parse(payload)
        .ifPresentOrElse(
            bus::publish,
            () -> {
              dropped.incrementAndGet();
              LOG.warn("payload do NOTIFY descartado (fora do contrato)"); // nunca o conteúdo
            });
  }

  @Override
  public void onGap() {
    bus.sourceLost();
  }

  /** Payloads descartados desde a partida (observabilidade/testes). */
  public long dropped() {
    return dropped.get();
  }
}
