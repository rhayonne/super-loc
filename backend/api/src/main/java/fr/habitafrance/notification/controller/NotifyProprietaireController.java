package fr.habitafrance.notification.controller;

import fr.habitafrance.notification.dto.NotifyOwnerRequest;
import fr.habitafrance.notification.dto.NotifyResponse;
import fr.habitafrance.notification.service.NewOwnerNoticeService;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** Rota PÚBLICA (sem JWT): as proteções estão no serviço. */
@RestController
@RequestMapping("/functions/v1")
class NotifyProprietaireController {
  private final NewOwnerNoticeService service;
  private final ClientIpResolver ips;

  NotifyProprietaireController(NewOwnerNoticeService service, ClientIpResolver ips) {
    this.service = service;
    this.ips = ips;
  }

  @PostMapping("/notify-proprietaire")
  NotifyResponse notifyOwner(
      @RequestBody(required = false) NotifyOwnerRequest body, HttpServletRequest request) {
    String email = body == null ? null : body.email();
    String note = body == null ? null : body.note();
    return NotifyMapper.response(service.notify(email, note, ips.resolve(request)));
  }
}
