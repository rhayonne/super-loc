package fr.habitafrance.temps_reel.controller;

import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.temps_reel.service.StreamService;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Optional;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** {@code GET /realtime/v1/stream}: SSE. Só HTTP aqui; as regras estão no serviço. */
@RestController
@RequestMapping("/realtime/v1")
class RealtimeController {
  private final StreamService service;

  RealtimeController(StreamService service) {
    this.service = service;
  }

  @GetMapping("/stream")
  void stream(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestHeader(name = "Last-Event-ID", required = false) String lastEventId,
      HttpServletResponse response) {
    if (who == null) {
      throw new ApiException(ErrorCode.BAD_JWT);
    }
    service.stream(who, Optional.ofNullable(lastEventId), new ServletEventSink(response));
  }
}
