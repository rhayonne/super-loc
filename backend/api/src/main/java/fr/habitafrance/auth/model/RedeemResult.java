package fr.habitafrance.auth.model;

/**
 * Resultado de /redeem: a sessão aberta + o tipo do token e se a conta ainda precisa ser
 * completada.
 */
public record RedeemResult(IssuedSession session, TokenKind kind, boolean needsCompletion) {}
