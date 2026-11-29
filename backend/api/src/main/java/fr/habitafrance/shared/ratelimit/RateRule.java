package fr.habitafrance.shared.ratelimit;

import java.time.Duration;

/** Regra de limite: no máximo {@code max} eventos por {@code window}. */
public record RateRule(int max, Duration window) {}
