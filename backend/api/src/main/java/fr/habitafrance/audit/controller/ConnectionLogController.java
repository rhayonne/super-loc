package fr.habitafrance.audit.controller;

import fr.habitafrance.audit.dto.ConnectionLogRequest;
import fr.habitafrance.audit.service.ConnectionLogService;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.compte.dto.OkResponse;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Optional;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class ConnectionLogController {
  private final ConnectionLogService service;
  private final ClientIpResolver ips;

  ConnectionLogController(ConnectionLogService service, ClientIpResolver ips) {
    this.service = service;
    this.ips = ips;
  }

  /** Corpo opcional ({@code timezone}); IP e User-Agent vêm dos cabeçalhos, não do corpo. */
  @PostMapping("/log-connection")
  OkResponse log(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestBody(required = false) ConnectionLogRequest body,
      HttpServletRequest request) {
    service.record(
        who,
        Optional.ofNullable(body).map(ConnectionLogRequest::timezone),
        new ClientContext(ips.resolve(request), request.getHeader("User-Agent")));
    return new OkResponse(true);
  }
}
