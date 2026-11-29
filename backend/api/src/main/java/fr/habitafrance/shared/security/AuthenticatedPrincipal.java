package fr.habitafrance.shared.security;

import java.util.UUID;

/** Quem está autenticado numa requisição: usuário + sessão (claim session_id do JWT). */
public record AuthenticatedPrincipal(UUID userId, UUID sessionId) {}
