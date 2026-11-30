package fr.habitafrance.temps_reel.config;

import fr.habitafrance.temps_reel.model.CloseReason;
import fr.habitafrance.temps_reel.repository.EventSource;
import fr.habitafrance.temps_reel.repository.SourceListener;
import fr.habitafrance.temps_reel.service.ConnectionRegistry;
import fr.habitafrance.temps_reel.service.SessionWatchdog;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.SmartLifecycle;

/**
 * Liga e desliga o tempo real junto com a aplicação. Fase MÁXIMA: no desligamento é a PRIMEIRA a
 * parar, antes do encerramento gracioso do Tomcat, senão ele esperaria os streams (que não acabam)
 * até o timeout. Bean {@code @Lazy(false)}: a produção sobe com inicialização preguiçosa e o LISTEN
 * tem de existir antes do primeiro cliente.
 */
final class RealtimeLifecycle implements SmartLifecycle {
  private static final Logger LOG = LoggerFactory.getLogger(RealtimeLifecycle.class);

  private final EventSource source;
  private final SourceListener listener;
  private final ConnectionRegistry registry;
  private final SessionWatchdog watchdog;
  private final RealtimeProperties props;
  private ScheduledExecutorService scheduler;
  private volatile boolean running;

  RealtimeLifecycle(
      EventSource source,
      SourceListener listener,
      ConnectionRegistry registry,
      SessionWatchdog watchdog,
      RealtimeProperties props) {
    this.source = source;
    this.listener = listener;
    this.registry = registry;
    this.watchdog = watchdog;
    this.props = props;
  }

  @Override
  public void start() {
    scheduler =
        Executors.newSingleThreadScheduledExecutor(
            r -> Thread.ofPlatform().daemon().name("realtime-watchdog").unstarted(r));
    scheduler.scheduleWithFixedDelay(
        watchdog::sweep, props.revalidateSeconds(), props.revalidateSeconds(), TimeUnit.SECONDS);
    source.start(listener);
    running = true;
    LOG.info("tempo real iniciado");
  }

  @Override
  public void stop() {
    running = false;
    registry.closeAll(CloseReason.SERVER_SHUTDOWN);
    if (scheduler != null) {
      scheduler.shutdownNow();
    }
    source.stop();
  }

  @Override
  public boolean isRunning() {
    return running;
  }

  @Override
  public int getPhase() {
    return Integer.MAX_VALUE;
  }
}
