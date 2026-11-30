package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.RealtimeEvent;
import java.util.Optional;

/**
 * Barramento de eventos em memória: entrega cada evento SÓ aos assinantes que estão na audiência.
 */
public interface EventBus {
  /**
   * Registra o assinante. Com {@code after}, repete (filtrado pela audiência dele) o que aconteceu
   * depois do cursor; se o cursor não puder ser retomado, o assinante recebe um resync.
   */
  Subscription subscribe(Subscriber subscriber, Optional<EventId> after);

  void publish(RealtimeEvent event);

  /**
   * A escuta do banco caiu e voltou: eventos podem ter se perdido. Todos releem; cursores morrem.
   */
  void sourceLost();
}
