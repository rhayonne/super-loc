package fr.habitafrance.audit.model;

import java.util.regex.Pattern;

/** Aparelho e navegador deduzidos do User-Agent (mesmas regras de {@code log-connection}). */
public record UserAgentInfo(String device, String browser) {
  private static final Pattern IPHONE = Pattern.compile("iPhone", Pattern.CASE_INSENSITIVE);
  private static final Pattern IPAD = Pattern.compile("iPad", Pattern.CASE_INSENSITIVE);
  private static final Pattern ANDROID = Pattern.compile("Android", Pattern.CASE_INSENSITIVE);
  private static final Pattern CROS = Pattern.compile("CrOS", Pattern.CASE_INSENSITIVE);
  private static final Pattern WINDOWS = Pattern.compile("Windows NT", Pattern.CASE_INSENSITIVE);
  private static final Pattern MAC =
      Pattern.compile("Macintosh|Mac OS X", Pattern.CASE_INSENSITIVE);
  private static final Pattern LINUX = Pattern.compile("Linux", Pattern.CASE_INSENSITIVE);

  public static UserAgentInfo parse(String ua) {
    String s = ua == null ? "" : ua;
    return new UserAgentInfo(device(s), browser(s));
  }

  private static String device(String ua) {
    if (IPHONE.matcher(ua).find()) {
      return "iPhone";
    }
    if (IPAD.matcher(ua).find()) {
      return "iPad";
    }
    if (ANDROID.matcher(ua).find()) {
      return "Android";
    }
    if (CROS.matcher(ua).find()) {
      return "ChromeOS";
    }
    if (WINDOWS.matcher(ua).find()) {
      return "Windows";
    }
    if (MAC.matcher(ua).find()) {
      return "Mac";
    }
    return LINUX.matcher(ua).find() ? "Linux" : "Inconnu";
  }

  private static String browser(String ua) {
    String[][] regras = {
      {"Edg/", "Edge"},
      {"OPR/", "Opera"},
      {"YaBrowser", "Yandex"},
      {"SamsungBrowser", "Samsung"},
      {"Chrome/", "Chrome"},
      {"Firefox/", "Firefox"},
      {"Safari/", "Safari"}
    };
    String minusculo = ua.toLowerCase(java.util.Locale.ROOT);
    for (String[] r : regras) {
      if (minusculo.contains(r[0].toLowerCase(java.util.Locale.ROOT))) {
        return r[1];
      }
    }
    return "Inconnu";
  }
}
