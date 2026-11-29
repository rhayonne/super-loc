package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.PasswordChangeRequest;
import fr.habitafrance.auth.dto.UserResponse;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.service.PasswordChangeService;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.util.Optional;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class PasswordChangeController {
  private final PasswordChangeService service;
  private final RequestContexts contexts;

  PasswordChangeController(PasswordChangeService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  /** Devolve o objeto {@code user} (a sessão atual continua valendo; as outras foram revogadas). */
  @PostMapping("/password/change")
  UserResponse change(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @Valid @RequestBody PasswordChangeRequest body,
      HttpServletRequest request) {
    Optional<ClearPassword> atual =
        body.currentPassword() == null || body.currentPassword().isEmpty()
            ? Optional.empty()
            : Optional.of(new ClearPassword(body.currentPassword()));
    return AuthMapper.user(
        service.change(who, atual, new ClearPassword(body.newPassword()), contexts.of(request)));
  }
}
