package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.SignupRequest;
import fr.habitafrance.auth.dto.UserResponse;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.service.SignupService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class SignupController {
  /** Só estas chaves do corpo chegam ao serviço (o banco aplica a lista branca de novo). */
  private static final Set<String> CHAVES =
      Set.of("full_name", "phone", "date_of_birth", "age", "type_code");

  private final SignupService service;
  private final RequestContexts contexts;

  SignupController(SignupService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  /**
   * Resposta NEUTRA (200, mesmo formato com a conta nova ou já existente): um {@code user} de
   * fachada, com id aleatório e sem sessão. O cliente mostra « vérifiez votre e-mail ».
   */
  @PostMapping("/signup")
  UserResponse signup(
      @Valid @RequestBody SignupRequest body,
      @RequestParam(name = "redirect_to", required = false) String redirectTo,
      HttpServletRequest request) {
    Map<String, String> meta = new LinkedHashMap<>();
    if (body.data() != null) {
      body.data()
          .forEach(
              (k, v) -> {
                if (CHAVES.contains(k) && v != null) {
                  meta.put(k, String.valueOf(v));
                }
              });
    }
    service.signup(
        body.email(),
        new ClearPassword(body.password()),
        meta,
        Optional.ofNullable(redirectTo),
        contexts.of(request));
    return AuthMapper.pendingSignup(body.email());
  }
}
