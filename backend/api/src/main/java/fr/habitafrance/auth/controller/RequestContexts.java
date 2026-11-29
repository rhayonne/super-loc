package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.stereotype.Component;

/**
 * Extrai IP e User-Agent da requisição (única parte "HTTP" que desce até o serviço, como dado
 * simples).
 */
@Component
class RequestContexts {
  private final ClientIpResolver ips;

  RequestContexts(ClientIpResolver ips) {
    this.ips = ips;
  }

  ClientContext of(HttpServletRequest request) {
    String ua = request.getHeader("User-Agent");
    return new ClientContext(
        ips.resolve(request), ua == null ? null : ua.substring(0, Math.min(ua.length(), 400)));
  }
}
