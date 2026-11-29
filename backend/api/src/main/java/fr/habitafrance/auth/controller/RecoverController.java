package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.RecoverRequest;
import fr.habitafrance.auth.service.RecoveryService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.util.Map;
import java.util.Optional;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class RecoverController {
  private final RecoveryService service;
  private final RequestContexts contexts;

  RecoverController(RecoveryService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  /** Sempre {@code 200 {}} (neutro); só 429 por limite. */
  @PostMapping("/recover")
  Map<String, Object> recover(
      @Valid @RequestBody RecoverRequest body,
      @RequestParam(name = "redirect_to", required = false) String redirectTo,
      HttpServletRequest request) {
    service.recover(body.email(), Optional.ofNullable(redirectTo), contexts.of(request));
    return Map.of();
  }
}
