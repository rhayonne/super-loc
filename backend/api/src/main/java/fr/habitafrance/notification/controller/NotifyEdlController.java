package fr.habitafrance.notification.controller;

import fr.habitafrance.notification.dto.NotifyEdlRequest;
import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.model.EdlEvent;
import fr.habitafrance.notification.model.EdlNotice;
import fr.habitafrance.notification.service.EdlNoticeService;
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
class NotifyEdlController {
  private final EdlNoticeService service;

  NotifyEdlController(EdlNoticeService service) {
    this.service = service;
  }

  @PostMapping("/notify-edl")
  NotifyResponse notifyEdl(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody NotifyEdlRequest body) {
    if (body.edlId() == null) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "edlId requis.", 400);
    }
    EdlEvent event =
        EdlEvent.parse(body.event())
            .orElseThrow(() -> new ApiException(ErrorCode.BAD_REQUEST, "Événement inconnu.", 400));
    return NotifyMapper.response(
        service.notifyEdl(
            who,
            new EdlNotice(
                body.edlId(),
                event,
                NotifyMapper.optional(body.locataireNom()),
                NotifyMapper.optional(body.mailTo()),
                NotifyMapper.optional(body.comodo()),
                NotifyMapper.optional(body.texte()))));
  }
}
