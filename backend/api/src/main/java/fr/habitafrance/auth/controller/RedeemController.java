package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.RedeemRequest;
import fr.habitafrance.auth.dto.RedeemResponse;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.service.RedeemService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.util.Optional;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/auth/v1")
class RedeemController {
  private final RedeemService service;
  private final RequestContexts contexts;

  RedeemController(RedeemService service, RequestContexts contexts) {
    this.service = service;
    this.contexts = contexts;
  }

  @PostMapping("/redeem")
  RedeemResponse redeem(@Valid @RequestBody RedeemRequest body, HttpServletRequest request) {
    Optional<TokenKind> kind = Optional.empty();
    if (body.kind() != null && !body.kind().isBlank()) {
      // tipo desconhecido = mesma resposta de qualquer recusa (nada a distinguir)
      kind =
          Optional.of(
              TokenKind.fromCode(body.kind())
                  .orElseThrow(() -> new ApiException(ErrorCode.OTP_EXPIRED)));
    }
    return AuthMapper.redeem(
        service.redeem(new OneTimeToken(body.token()), kind, contexts.of(request)));
  }
}
