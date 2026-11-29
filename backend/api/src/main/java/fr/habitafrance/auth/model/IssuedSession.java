package fr.habitafrance.auth.model;

/** Sessão recém-aberta: o que o cliente recebe (access + refresh + usuário). */
public record IssuedSession(
    SessionId sessionId,
    AccessToken accessToken,
    long expiresIn,
    long expiresAt,
    RefreshToken refreshToken,
    AuthUser user,
    SessionOrigin origin) {}
