package fr.habitafrance.notification.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.repository.PlatformSettingsRepository;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Duration;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Só a administração da plataforma (super_admin/admin_systeme ATIVOS); conteúdo vindo do servidor.
 */
@Service
public class DefaultAccountActivationNoticeService implements AccountActivationNoticeService {
  private final CallerResolver callers;
  private final ProfilRepository profils;
  private final PlatformSettingsRepository platform;
  private final MailSender mail;
  private final ActivationMailComposer composer;
  private final Throttle throttle;
  private final String appBase;
  private final RateRule perUser;

  public DefaultAccountActivationNoticeService(
      CallerResolver callers,
      ProfilRepository profils,
      PlatformSettingsRepository platform,
      @Qualifier("smtpMailSender") MailSender mail,
      ActivationMailComposer composer,
      Throttle throttle,
      AppProperties app,
      RateLimitProperties limits) {
    this.callers = callers;
    this.profils = profils;
    this.platform = platform;
    this.mail = mail;
    this.composer = composer;
    this.throttle = throttle;
    this.appBase = MailBase.appBase(app.appUrl());
    this.perUser = new RateRule(limits.functionsPerMinute(), Duration.ofMinutes(1));
  }

  @Override
  public NotifyResult notifyActivated(AuthenticatedPrincipal who, UserId target) {
    Appelant caller = callers.resolve(who);
    if (!caller.isActive() || !caller.type().isPlateforme()) {
      throw new ApiException(ErrorCode.FORBIDDEN, "Réservé aux administrateurs.");
    }
    throttle.check("fn-notify-activation", caller.id().toString(), perUser);
    Profil compte =
        profils
            .find(target)
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Compte introuvable."));
    if (!compte.active()) {
      // não se anuncia uma ativação que não aconteceu
      throw new ApiException(ErrorCode.BAD_REQUEST, "Ce compte n'est pas activé.", 400);
    }
    Email to =
        MailBase.email(compte.email())
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Compte introuvable."));
    return NotifyResult.delivered(
        mail.send(
            composer.compose(
                to, compte.fullName(), appBase, platform.supportEmail(), compte.email())));
  }
}
