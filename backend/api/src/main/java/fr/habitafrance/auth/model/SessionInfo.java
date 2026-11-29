package fr.habitafrance.auth.model;

import java.time.Instant;

public record SessionInfo(
    UserId userId, SessionOrigin origin, Instant createdAt, Instant notAfter, boolean valid) {}
