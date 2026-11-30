package fr.habitafrance.audit.controller;

import fr.habitafrance.audit.dto.SignatureAuditRequest;
import fr.habitafrance.audit.dto.SignatureAuditResponse;
import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.audit.service.SignatureAuditService;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Set;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/functions/v1")
class SignatureAuditController {
  private static final Set<String> DOCUMENTS = Set.of("edl", "bail");
  private final SignatureAuditService service;
  private final ClientIpResolver ips;

  SignatureAuditController(SignatureAuditService service, ClientIpResolver ips) {
    this.service = service;
    this.ips = ips;
  }

  @PostMapping("/record-signature-audit")
  SignatureAuditResponse record(
      @AuthenticationPrincipal AuthenticatedPrincipal who,
      @RequestBody SignatureAuditRequest body,
      HttpServletRequest request) {
    if (body.edlId() == null || isBlank(body.documentType()) || isBlank(body.role())) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "Paramètres manquants.", 400);
    }
    SignerRole role = SignerRole.parse(body.role()).orElse(null);
    if (role == null || !DOCUMENTS.contains(body.documentType())) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "Paramètres invalides.", 400);
    }
    String hash =
        service.record(
            who,
            body.edlId(),
            body.documentType(),
            role,
            new ClientContext(ips.resolve(request), request.getHeader("User-Agent")));
    return new SignatureAuditResponse(true, hash);
  }

  private static boolean isBlank(String s) {
    return s == null || s.isBlank();
  }
}
