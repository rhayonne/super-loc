package fr.habitafrance.temps_reel.service;

import fr.habitafrance.temps_reel.model.ClientEvent;
import fr.habitafrance.temps_reel.model.EventId;
import fr.habitafrance.temps_reel.model.ResyncReason;
import java.util.UUID;

/**
 * Quem recebe eventos do barramento. Os métodos são chamados com o barramento travado: NUNCA podem
 * bloquear nem fazer E/S (quem escreve no cliente é outra thread, alimentada por uma fila).
 */
public interface Subscriber {
  /** Dono da conexão: o único cujos eventos lhe chegam. */
  UUID userId();

  void onChange(EventId id, ClientEvent event);

  /** Eventos foram perdidos: tudo o que estava pendente vale menos que reler. */
  void onResync(ResyncReason reason);
}
