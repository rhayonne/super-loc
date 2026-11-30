package fr.habitafrance.invitation.controller;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.invitation.dto.DeleteInvitationResponse;
import fr.habitafrance.invitation.dto.InviteLocataireRequest;
import fr.habitafrance.invitation.dto.InviteResponse;
import fr.habitafrance.invitation.dto.TestMailResponse;
import fr.habitafrance.invitation.model.CreateInvitation;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendInvitation;
import fr.habitafrance.invitation.model.TestMailReport;
import fr.habitafrance.invitation.model.TestMailRequest;
import fr.habitafrance.invitation.service.InviteLocataireService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;
import java.util.UUID;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * {@code POST /functions/v1/invite-locataire}. Precedência dos modos como na edge function: test,
 * resend, del, create. Só HTTP aqui: nenhuma regra de negócio.
 */
@RestController
@RequestMapping("/functions/v1")
class InviteLocataireController {
  private static final String USER_ID_OBRIGATORIO = "userId est obligatoire.";
  private final InviteLocataireService service;

  InviteLocataireController(InviteLocataireService service) {
    this.service = service;
  }

  @PostMapping("/invite-locataire")
  ResponseEntity<Object> invite(
      @AuthenticationPrincipal AuthenticatedPrincipal who, @RequestBody InviteLocataireRequest b) {
    if (Boolean.TRUE.equals(b.test())) {
      return test(who, b);
    }
    if (Boolean.TRUE.equals(b.resend())) {
      InviteResult r =
          service.resend(
              who,
              new ResendInvitation(
                  userId(b.userId()),
                  opt(b.immeubleNom()),
                  opt(b.chambreNom()),
                  opt(b.dateEntree()),
                  opt(b.mailTo()),
                  opt(b.redirectTo())));
      return ResponseEntity.ok(response(null, r));
    }
    if (Boolean.TRUE.equals(b.del())) {
      service.delete(who, userId(b.userId()));
      return ResponseEntity.ok(new DeleteInvitationResponse(true));
    }
    InviteResult r =
        service.create(
            who,
            new CreateInvitation(
                b.fullName(),
                b.email(),
                opt(b.phone()),
                opt(b.dateOfBirth()),
                opt(b.proprietaireId()).flatMap(InviteLocataireController::tryUserId),
                opt(b.immeubleNom()),
                opt(b.chambreNom()),
                opt(b.dateEntree()),
                opt(b.mailTo()),
                opt(b.redirectTo())));
    return ResponseEntity.ok(response(r.userId().toString(), r));
  }

  private ResponseEntity<Object> test(AuthenticatedPrincipal who, InviteLocataireRequest b) {
    TestMailReport r =
        service.sendTest(
            who,
            new TestMailRequest(
                opt(b.email()),
                opt(b.mailTo()),
                opt(b.fullName()),
                opt(b.emailType()),
                opt(b.immeubleNom()),
                opt(b.chambreNom()),
                opt(b.dateEntree()),
                opt(b.redirectTo())));
    TestMailResponse body =
        new TestMailResponse(
            r.ok(),
            true,
            r.emailType(),
            r.recipient(),
            r.subject(),
            r.activationLink(),
            true,
            r.smtpConfigured(),
            r.requestedBy(),
            r.durationMs(),
            r.timestamp().toString(),
            r.smtpError().orElse(null));
    return ResponseEntity.status(r.ok() ? 200 : 502).body(body);
  }

  private static InviteResponse response(String userId, InviteResult r) {
    return new InviteResponse(
        userId, r.emailSent(), r.emailSent() ? null : "L'e-mail n'a pas pu être envoyé.");
  }

  private static UserId userId(String raw) {
    return tryUserId(raw)
        .orElseThrow(() -> new ApiException(ErrorCode.BAD_REQUEST, USER_ID_OBRIGATORIO, 400));
  }

  private static Optional<UserId> tryUserId(String raw) {
    try {
      return Optional.of(new UserId(UUID.fromString(raw)));
    } catch (IllegalArgumentException | NullPointerException e) {
      return Optional.empty();
    }
  }

  private static Optional<String> opt(String s) {
    return Optional.ofNullable(s).filter(v -> !v.isBlank());
  }
}
