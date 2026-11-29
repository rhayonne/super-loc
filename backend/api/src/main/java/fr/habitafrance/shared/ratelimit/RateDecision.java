package fr.habitafrance.shared.ratelimit;

public record RateDecision(boolean allowed, long retryAfterSeconds) {
  public static RateDecision ok() {
    return new RateDecision(true, 0);
  }
}
