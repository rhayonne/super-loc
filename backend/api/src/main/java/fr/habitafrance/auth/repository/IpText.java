package fr.habitafrance.auth.repository;

import java.util.regex.Pattern;

/** O IP vai ao banco como texto convertido para inet: só se tiver cara de IP (senão null). */
final class IpText {
  private static final Pattern IP = Pattern.compile("^[0-9a-fA-F:.]{2,45}$");

  private IpText() {}

  static String valid(String ip) {
    return ip != null && IP.matcher(ip).matches() ? ip : null;
  }
}
