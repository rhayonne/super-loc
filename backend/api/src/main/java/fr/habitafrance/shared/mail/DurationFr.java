package fr.habitafrance.shared.mail;

/** Duração legível em francês para a validade dos links ("24 heures", "30 minutes"). */
public final class DurationFr {
  private DurationFr() {}

  public static String format(long seconds) {
    long minutes = seconds / 60;
    long hours = seconds / 3600;
    long days = seconds / 86_400;
    if (days >= 2 && seconds % 86_400 == 0) {
      return days + " jours";
    }
    if (hours >= 1) {
      return hours + (hours == 1 ? " heure" : " heures");
    }
    long m = Math.max(1, minutes);
    return m + (m == 1 ? " minute" : " minutes");
  }
}
