package fr.habitafrance.compte.controller;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.dto.ManageUserAuthRequest;
import fr.habitafrance.compte.dto.OkResponse;
import fr.habitafrance.compte.model.AdminAction;
import fr.habitafrance.compte.service.AccountAdminService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Optional;
import java.util.UUID;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class ManageUserAuthController {
  private static final String INVALIDO =
      "Paramètres invalides (targetUserId, action: ban|unban|set_password)";
  private final AccountAdminService service;
  private final ClientIpResolver ips;

  ManageUserAuthController(AccountAdminService service, ClientIpResolver ips) {
    this.service = service;
    this.ips = ips;
  }

  @PostMapping("/manage-user-auth")
  OkResponse manage(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestBody ManageUserAuthRequest body,
      HttpServletRequest request) {
    AdminAction action =
        AdminAction.parse(body.action())
            .orElseThrow(() -> new ApiException(ErrorCode.BAD_REQUEST, INVALIDO, 400));
    UserId target = parseTarget(body.targetUserId());
    Optional<ClearPassword> password =
        Optional.ofNullable(body.newPassword()).map(ClearPassword::new);
    service.manage(who, target, action, password, new ClientContext(ips.resolve(request), null));
    return new OkResponse(true);
  }

  private static UserId parseTarget(String raw) {
    try {
      return new UserId(UUID.fromString(raw));
    } catch (IllegalArgumentException | NullPointerException e) {
      throw new ApiException(ErrorCode.BAD_REQUEST, INVALIDO, 400);
    }
  }
}
