package fr.habitafrance.invitation.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccountCommands;
import fr.habitafrance.auth.service.ActivationStatus;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.invitation.model.CreateInvitation;
import fr.habitafrance.invitation.model.InvitationKind;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.invitation.model.ResendInvitation;
import fr.habitafrance.invitation.model.TestMailReport;
import fr.habitafrance.invitation.model.TestMailRequest;
import fr.habitafrance.invitation.repository.InvitationRepository;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Clock;
import java.time.Duration;
import java.util.List;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

@Service
public class DefaultInviteLocataireService implements InviteLocataireService {
  private static final int MAX_NAME = 80;
  private final CallerResolver callers;
  private final InvitationPolicy policy;
  private final InvitationService invitations;
  private final ProfilRepository profils;
  private final ActivationStatus activation;
  private final InvitationRepository repository;
  private final EdlAccess edls;
  private final AccountCommands accounts;
  private final MailSender mail;
  private final InvitationMailComposer composer;
  private final LinkFactory links;
  private final Throttle throttle;
  private final Clock clock;
  private final RateRule perUser;

  public DefaultInviteLocataireService(
      CallerResolver callers,
      InvitationPolicy policy,
      InvitationService invitations,
      ProfilRepository profils,
      ActivationStatus activation,
      InvitationRepository repository,
      EdlAccess edls,
      AccountCommands accounts,
      @Qualifier("smtpMailSender") MailSender mail,
      InvitationMailComposer composer,
      LinkFactory links,
      Throttle throttle,
      Clock clock,
      RateLimitProperties limits) {
    this.callers = callers;
    this.policy = policy;
    this.invitations = invitations;
    this.profils = profils;
    this.activation = activation;
    this.repository = repository;
    this.edls = edls;
    this.accounts = accounts;
    this.mail = mail;
    this.composer = composer;
    this.links = links;
    this.throttle = throttle;
    this.clock = clock;
    this.perUser = new RateRule(limits.functionsPerMinute(), Duration.ofMinutes(1));
  }

  @Override
  public InviteResult create(AuthenticatedPrincipal who, CreateInvitation c) {
    Appelant caller = callers.resolve(who);
    policy.requireManager(caller);
    throttle.check("fn-invite", caller.id().toString(), perUser);
    if (c.fullName() == null
        || c.fullName().isBlank()
        || c.email() == null
        || c.email().isBlank()) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "fullName et email sont obligatoires.", 400);
    }
    // « inviteur » = o chamador autenticado; só o super admin pode convidar em nome de outro
    // bailleur
    UserId inviter =
        caller.type() == fr.habitafrance.compte.model.TypeCompte.SUPER_ADMIN
            ? c.onBehalfOf().orElse(caller.id())
            : caller.id();
    String bailleur =
        inviter.equals(caller.id())
            ? caller.fullName()
            : profils.find(inviter).map(Profil::fullName).orElse("");
    InviteResult result;
    try {
      result =
          invitations.invite(
              new InviteCommand(
                  c.email(),
                  Optional.of(c.fullName().strip()),
                  c.phone(),
                  c.dateOfBirth(),
                  clean(caller.fullName()),
                  caller.type().code(),
                  caller.id(),
                  clean(bailleur),
                  c.immeubleNom().map(s -> clean(s, 120)),
                  c.chambreNom().map(s -> clean(s, 120)),
                  c.dateEntree(),
                  c.mailTo(),
                  c.redirectTo()));
    } catch (ApiException e) {
      throw new ApiException(
          ErrorCode.BAD_REQUEST,
          e.code() == ErrorCode.USER_ALREADY_EXISTS
              ? "Un compte avec cet e-mail existe déjà."
              : "Création du compte impossible.",
          400);
    }
    repository.setInviter(result.userId(), inviter);
    if (result.emailSent()) {
      repository.markSent(result.userId());
    }
    return result;
  }

  @Override
  public InviteResult resend(AuthenticatedPrincipal who, ResendInvitation c) {
    Appelant caller = callers.resolve(who);
    policy.requireManager(caller);
    throttle.check("fn-invite", caller.id().toString(), perUser);
    Profil target =
        profils
            .find(c.target())
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Utilisateur introuvable."));
    boolean pending = activation.pending(List.of(target.id())).contains(target.id());
    policy.requireMayResend(caller, target, pending);
    String bailleur =
        target
            .invitedBy()
            .flatMap(profils::find)
            .map(Profil::fullName)
            .filter(n -> !n.isBlank())
            .orElse(caller.fullName());
    ResendCommand cmd =
        new ResendCommand(
            target.id(),
            caller.id(),
            clean(bailleur),
            c.immeubleNom().map(s -> clean(s, 120)),
            c.chambreNom().map(s -> clean(s, 120)),
            c.dateEntree(),
            c.mailTo(),
            c.redirectTo());
    InviteResult result = pending ? invitations.resend(cmd) : invitations.reset(cmd);
    if (result.emailSent()) {
      repository.markSent(result.userId());
    }
    return result;
  }

  @Override
  public void delete(AuthenticatedPrincipal who, UserId targetId) {
    Appelant caller = callers.resolve(who);
    policy.requireManager(caller);
    Profil target =
        profils
            .find(targetId)
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Utilisateur introuvable."));
    // autorização ANTES de revelar o estado do alvo (ativado / com contratos)
    policy.requireMayDeleteInvitation(caller, target);
    if (!activation.pending(List.of(targetId)).contains(targetId)) {
      throw new ApiException(
          ErrorCode.BAD_REQUEST,
          "Ce compte est déjà activé ; il ne peut pas être supprimé ici.",
          400);
    }
    if (edls.contractCountOf(targetId) > 0) {
      throw new ApiException(
          ErrorCode.BAD_REQUEST,
          "Ce compte est associé à des contrats — suppression impossible.",
          400);
    }
    accounts.delete(targetId, caller.id(), ClientContext.unknown());
  }

  @Override
  public TestMailReport sendTest(AuthenticatedPrincipal who, TestMailRequest c) {
    long start = clock.millis();
    Appelant caller = callers.resolve(who);
    policy.requireSuperAdmin(caller);
    throttle.check("fn-invite-test", caller.id().toString(), perUser);
    String to = c.mailTo().or(c::email).orElse("");
    Email dest;
    try {
      dest = Email.of(to);
    } catch (InvalidEmailException e) {
      throw new ApiException(ErrorCode.BAD_REQUEST, "email (ou mailTo) requis pour le test.", 400);
    }
    boolean reset = c.emailType().filter("reset"::equals).isPresent();
    String link = links.root(c.redirectTo());
    var message =
        composer.compose(
            reset ? InvitationKind.RESET : InvitationKind.INVITE,
            dest,
            Optional.of(c.fullName().orElse("Test HabitaFrance")),
            caller.fullName(),
            c.immeubleNom().map(s -> clean(s, 120)),
            c.chambreNom().map(s -> clean(s, 120)),
            c.dateEntree(),
            link,
            3_600);
    boolean sent = mail.send(message);
    return new TestMailReport(
        sent,
        reset ? "reset" : "invite",
        dest.value(),
        message.subject(),
        link,
        mail.isConfigured(),
        caller.email(),
        Math.max(0, clock.millis() - start),
        clock.instant(),
        sent ? Optional.empty() : Optional.of("L'e-mail n'a pas pu être envoyé."));
  }

  private static String clean(String value) {
    return clean(value, MAX_NAME);
  }

  /** Uma linha, sem {@code < >}, tamanho limitado (o escape HTML é feito à parte). */
  private static String clean(String value, int max) {
    String s =
        value == null ? "" : value.replaceAll("[\\r\\n\\t]+", " ").replaceAll("[<>]", "").strip();
    return s.length() > max ? s.substring(0, max) : s;
  }
}
