package fr.habitafrance.auth.dto;

public record SessionResponse(
    String accessToken,
    String tokenType,
    long expiresIn,
    long expiresAt,
    String refreshToken,
    UserResponse user) {}
