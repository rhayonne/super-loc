package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.PasswordSetRequest;
import fr.habitafrance.auth.dto.SessionResponse;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.service.PasswordSetService;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class PasswordSetController {
  private final PasswordSetService service;
  private final RequestContexts contexts;

  PasswordSetController(PasswordSetService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  /**
   * Devolve uma sessão NORMAL nova (mesmo formato do /token): a sessão limitada que fez a chamada e
   * todos os links pendentes morrem. Segunda chamada, sessão normal ou conta que já tem senha: 403.
   */
  @PostMapping("/password/set")
  SessionResponse set(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @Valid @RequestBody PasswordSetRequest body,
      HttpServletRequest request) {
    return AuthMapper.session(
        service.set(who, new ClearPassword(body.password()), contexts.of(request)));
  }
}
