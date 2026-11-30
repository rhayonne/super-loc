package fr.habitafrance.notification.controller;

import fr.habitafrance.notification.dto.NotifyRendezvousRequest;
import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.service.RendezvousNoticeService;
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
class NotifyRendezvousController {
  private final RendezvousNoticeService service;

  NotifyRendezvousController(RendezvousNoticeService service) {
    this.service = service;
  }

  @PostMapping("/notify-rendezvous")
  NotifyResponse notifyRendezvous(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestBody NotifyRendezvousRequest body) {
    if (body.visiteId() == null) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "visiteId requis.", 400);
    }
    return NotifyMapper.response(
        service.notifyRendezvous(who, body.visiteId(), NotifyMapper.optional(body.mailTo())));
  }
}
