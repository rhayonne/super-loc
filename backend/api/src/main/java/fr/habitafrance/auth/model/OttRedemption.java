package fr.habitafrance.auth.model;

public record OttRedemption(UserId userId, TokenKind kind, boolean needsCompletion) {}
