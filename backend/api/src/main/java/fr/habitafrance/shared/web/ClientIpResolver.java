package fr.habitafrance.shared.web;

import jakarta.servlet.http.HttpServletRequest;
import java.util.regex.Pattern;

/**
 * IP do cliente. Só confia em X-Forwarded-For se {@code TRUST_PROXY=true} (atrás do nosso proxy), e
 * então usa o ÚLTIMO elemento (o que o proxy acrescentou), nunca o primeiro (forjável pelo
 * cliente).
 */
public class ClientIpResolver {
  private static final Pattern IP = Pattern.compile("^[0-9a-fA-F:.]{2,45}$");
  private final boolean trustProxy;

  public ClientIpResolver(boolean trustProxy) {
    this.trustProxy = trustProxy;
  }

  public String resolve(HttpServletRequest request) {
    if (trustProxy) {
      String xff = request.getHeader("X-Forwarded-For");
      if (xff != null && !xff.isBlank()) {
        String[] partes = xff.split(",");
        String ultimo = partes[partes.length - 1].strip();
        if (IP.matcher(ultimo).matches() && (ultimo.contains(".") || ultimo.contains(":"))) {
          return ultimo;
        }
      }
    }
    return request.getRemoteAddr();
  }
}
