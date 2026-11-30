package fr.habitafrance.shared.security;

import java.time.Instant;
import java.util.UUID;

/**
 * Quem está autenticado numa requisição: usuário + sessão (claim session_id do JWT) + o vencimento
 * do token (claim exp; {@code null} = desconhecido). Conexões longas (SSE) fecham nesse instante.
 */
public record AuthenticatedPrincipal(UUID userId, UUID sessionId, Instant expiresAt) {
  /** Sem prazo conhecido (rotas de requisição curta). */
  public AuthenticatedPrincipal(UUID userId, UUID sessionId) {
    this(userId, sessionId, null);
  }
}
