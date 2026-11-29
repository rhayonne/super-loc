package fr.habitafrance.auth.dto;

/** Sessão + o tipo do token resgatado e se a conta ainda precisa ser completada (convite). */
public record RedeemResponse(
    String accessToken,
    String tokenType,
    long expiresIn,
    long expiresAt,
    String refreshToken,
    UserResponse user,
    String kind,
    boolean needsCompletion) {}
