package fr.habitafrance.temps_reel.service;

import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** Abre e mantém um stream de eventos para UM usuário autenticado. */
public interface StreamService {
  /**
   * Valida token e sessão, reserva a vaga e bloqueia escrevendo no {@code sink} até a conexão
   * terminar. Erros de admissão (401/429/503) saem como {@code ApiException} ANTES de escrever.
   */
  void stream(AuthenticatedPrincipal who, Optional<String> lastEventId, EventSink sink);
}
