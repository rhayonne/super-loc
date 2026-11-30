package fr.habitafrance.notification.service;

import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.model.VisiteContext;
import fr.habitafrance.notification.repository.VisiteRepository;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Duration;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/** A RLS de {@code Visites} (só o dono) decide o acesso; o destinatário vem da visita. */
@Service
public class DefaultRendezvousNoticeService implements RendezvousNoticeService {
  private final CallerResolver callers;
  private final VisiteRepository visites;
  private final MailSender mail;
  private final RendezvousMailComposer composer;
  private final DevMailOverride dev;
  private final Throttle throttle;
  private final RateRule perUser;

  public DefaultRendezvousNoticeService(
      CallerResolver callers,
      VisiteRepository visites,
      @Qualifier("smtpMailSender") MailSender mail,
      RendezvousMailComposer composer,
      DevMailOverride dev,
      Throttle throttle,
      RateLimitProperties limits) {
    this.callers = callers;
    this.visites = visites;
    this.mail = mail;
    this.composer = composer;
    this.dev = dev;
    this.throttle = throttle;
    this.perUser = new RateRule(limits.functionsPerMinute(), Duration.ofMinutes(1));
  }

  @Override
  public NotifyResult notifyRendezvous(
      AuthenticatedPrincipal who, long visiteId, Optional<String> mailTo) {
    Appelant caller = callers.resolve(who);
    throttle.check("fn-notify-rendezvous", caller.id().toString(), perUser);
    if (!visites.isVisibleTo(caller.id(), visiteId)) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Accès refusé à ce rendez-vous.");
    }
    VisiteContext v =
        visites
            .context(visiteId)
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Rendez-vous introuvable."));
    Optional<Email> real = MailBase.email(realAddress(v));
    Optional<Email> to = dev.honored(mailTo).or(() -> real);
    if (to.isEmpty()) {
      return NotifyResult.failed("aucun destinataire.");
    }
    boolean sent = mail.send(composer.compose(to.get(), v));
    if (sent) {
      visites.markNotified(visiteId);
    }
    return NotifyResult.delivered(sent).toRecipient(to.get().value());
  }

  /** E-mail do convidado (prioritário) ou, na falta, o do locatário ligado. */
  private static String realAddress(VisiteContext v) {
    String invite = v.inviteEmail() == null ? "" : v.inviteEmail().strip();
    if (!invite.isEmpty()) {
      return invite;
    }
    return v.locataireEmail() == null ? "" : v.locataireEmail().strip();
  }
}
