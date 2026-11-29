package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.service.LogoutService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class LogoutController {
  private final LogoutService service;
  private final RequestContexts contexts;

  LogoutController(LogoutService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  @PostMapping("/logout")
  ResponseEntity<Void> logout(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestParam(name = "scope", required = false) String scope,
      HttpServletRequest request) {
    RevokeScope s =
        RevokeScope.fromCode(scope)
            .orElseThrow(() -> new ApiException(ErrorCode.VALIDATION_FAILED));
    service.logout(who, s, contexts.of(request));
    return ResponseEntity.noContent().build();
  }
}
