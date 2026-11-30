package fr.habitafrance.compte.controller;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.compte.dto.SuccessResponse;
import fr.habitafrance.compte.service.AccountDeletionService;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class DeleteAccountController {
  private final AccountDeletionService service;
  private final ClientIpResolver ips;

  DeleteAccountController(AccountDeletionService service, ClientIpResolver ips) {
    this.service = service;
    this.ips = ips;
  }

  @PostMapping("/delete-account")
  SuccessResponse delete(
      @AuthenticationPrincipal AuthenticatedPrincipal who, HttpServletRequest request) {
    service.deleteOwnAccount(who, new ClientContext(ips.resolve(request), null));
    return new SuccessResponse(true);
  }
}
