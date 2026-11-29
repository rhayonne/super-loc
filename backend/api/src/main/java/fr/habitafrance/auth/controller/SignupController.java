package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.SessionResponse;
import fr.habitafrance.auth.dto.SignupRequest;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.service.SignupService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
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

  @PostMapping("/signup")
  SessionResponse signup(@Valid @RequestBody SignupRequest body, HttpServletRequest request) {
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
    return AuthMapper.session(
        service.signup(
            body.email(), new ClearPassword(body.password()), meta, contexts.of(request)));
  }
}
