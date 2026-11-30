package fr.habitafrance.temps_reel.config;

import fr.habitafrance.temps_reel.repository.EventSource;
import fr.habitafrance.temps_reel.repository.JdbcListenConnectionFactory;
import fr.habitafrance.temps_reel.repository.PostgresEventSource;
import fr.habitafrance.temps_reel.repository.SessionStatusRepository;
import fr.habitafrance.temps_reel.service.ConnectionRegistry;
import fr.habitafrance.temps_reel.service.DefaultEventBus;
import fr.habitafrance.temps_reel.service.DefaultStreamService;
import fr.habitafrance.temps_reel.service.EventBus;
import fr.habitafrance.temps_reel.service.EventRouter;
import fr.habitafrance.temps_reel.service.PayloadParser;
import fr.habitafrance.temps_reel.service.SessionWatchdog;
import fr.habitafrance.temps_reel.service.StreamService;
import java.time.Clock;
import java.util.concurrent.ThreadLocalRandom;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Lazy;

/** Beans do tempo real (E9a). */
@Configuration
public class RealtimeConfig {
  private static final int WATCHDOG_BATCH = 500;

  @Bean
  DefaultEventBus eventBus(RealtimeProperties props) {
    // época nova a cada partida e a cada perda da escuta (a-z0-9, <= 13 caracteres)
    return new DefaultEventBus(
        props.replayBuffer(),
        () -> Long.toString(ThreadLocalRandom.current().nextLong(Long.MAX_VALUE), 36));
  }

  @Bean
  ConnectionRegistry connectionRegistry(RealtimeProperties props) {
    return new ConnectionRegistry(props.maxPerUser(), props.maxTotal());
  }

  @Bean
  StreamService streamService(
      EventBus bus,
      ConnectionRegistry registry,
      SessionStatusRepository sessions,
      Clock clock,
      RealtimeProperties props) {
    return new DefaultStreamService(bus, registry, sessions, clock, props);
  }

  @Bean
  EventRouter eventRouter(EventBus bus) {
    return new EventRouter(new PayloadParser(), bus);
  }

  @Bean
  SessionWatchdog sessionWatchdog(ConnectionRegistry registry, SessionStatusRepository sessions) {
    return new SessionWatchdog(registry, sessions, WATCHDOG_BATCH);
  }

  @Bean
  EventSource eventSource(
      RealtimeProperties props,
      @Value("${spring.datasource.url}") String url,
      @Value("${spring.datasource.username}") String user,
      @Value("${spring.datasource.password:}") String password) {
    return new PostgresEventSource(
        new JdbcListenConnectionFactory(url, user, password, "habitafrance-realtime"), props);
  }

  @Bean
  @Lazy(false)
  RealtimeLifecycle realtimeLifecycle(
      EventSource source,
      EventRouter router,
      ConnectionRegistry registry,
      SessionWatchdog watchdog,
      RealtimeProperties props) {
    return new RealtimeLifecycle(source, router, registry, watchdog, props);
  }
}
