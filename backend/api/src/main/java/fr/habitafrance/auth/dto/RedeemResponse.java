package fr.habitafrance.auth.dto;

/**
 * Sessão + o tipo do token resgatado e se a conta ainda precisa ser completada (convite). Para o
 * link de confirmação a sessão é LIMITADA e {@code passwordSetupRequired} é verdadeiro: o app tem
 * de pedir a primeira senha e chamar POST /password/set.
 */
public record RedeemResponse(
    String accessToken,
    String tokenType,
    long expiresIn,
    long expiresAt,
    String refreshToken,
    UserResponse user,
    String kind,
    boolean needsCompletion,
    boolean passwordSetupRequired) {}
