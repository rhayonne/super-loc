package fr.habitafrance.auth.model;

import java.util.Optional;

/** Resultado de {@code signup_pending}. O id pode faltar na corrida rara entre duas inscrições. */
public record SignupOutcome(Optional<UserId> userId, SignupStatus status) {}
