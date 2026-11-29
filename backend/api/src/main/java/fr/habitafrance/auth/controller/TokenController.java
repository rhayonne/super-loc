package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.PasswordGrantRequest;
import fr.habitafrance.auth.dto.RefreshGrantRequest;
import fr.habitafrance.auth.dto.SessionResponse;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.service.PasswordLoginService;
import fr.habitafrance.auth.service.RefreshService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1/token")
class TokenController {
  private final PasswordLoginService login;
  private final RefreshService refresh;
  private final RequestContexts contexts;

  TokenController(PasswordLoginService login, RefreshService refresh, RequestContexts contexts) {
    this.login = login;
    this.refresh = refresh;
    this.contexts = contexts;
  }

  @PostMapping(params = "grant_type=password")
  SessionResponse password(
      @Valid @RequestBody PasswordGrantRequest body, HttpServletRequest request) {
    return AuthMapper.session(
        login.login(body.email(), new ClearPassword(body.password()), contexts.of(request)));
  }

  @PostMapping(params = "grant_type=refresh_token")
  SessionResponse refresh(
      @Valid @RequestBody RefreshGrantRequest body, HttpServletRequest request) {
    return AuthMapper.session(
        refresh.refresh(new RefreshToken(body.refreshToken()), contexts.of(request)));
  }

  /** Qualquer outro grant_type (ou nenhum). */
  @PostMapping
  SessionResponse outro() {
    throw new ApiException(ErrorCode.VALIDATION_FAILED, "Unsupported grant_type");
  }
}
