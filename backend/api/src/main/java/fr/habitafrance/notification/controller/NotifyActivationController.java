package fr.habitafrance.notification.controller;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.dto.NotifyActivationRequest;
import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.service.AccountActivationNoticeService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.UUID;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class NotifyActivationController {
  private final AccountActivationNoticeService service;

  NotifyActivationController(AccountActivationNoticeService service) {
    this.service = service;
  }

  @PostMapping("/notify-activation")
  NotifyResponse notifyActivation(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestBody NotifyActivationRequest body) {
    UserId target;
    try {
      target = new UserId(UUID.fromString(body.targetUserId()));
    } catch (IllegalArgumentException | NullPointerException e) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "targetUserId requis.", 400);
    }
    return NotifyMapper.response(service.notifyActivated(who, target));
  }
}
