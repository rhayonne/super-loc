package fr.habitafrance.notification.controller;

import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.dto.SendQuittanceRequest;
import fr.habitafrance.notification.service.QuittanceNoticeService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class SendQuittanceController {
  private final QuittanceNoticeService service;

  SendQuittanceController(QuittanceNoticeService service) {
    this.service = service;
  }

  @PostMapping("/send-quittance")
  NotifyResponse send(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody SendQuittanceRequest body) {
    if (body.recetteId() == null || body.recetteId() <= 0) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "recetteId requis.", 400);
    }
    return NotifyMapper.response(
        service.send(who, body.recetteId(), NotifyMapper.optional(body.mailTo())));
  }
}
