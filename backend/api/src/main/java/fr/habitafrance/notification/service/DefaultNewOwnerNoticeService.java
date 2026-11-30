package fr.habitafrance.notification.service;

import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.notification.config.NotificationProperties;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.repository.PlatformSettingsRepository;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Locale;
import java.util.Optional;
import java.util.stream.Stream;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Proteções (a rota é pública): (1) nome/telefone são RELIDOS da conta, nunca do corpo; (2) só vale
 * para uma conta proprietaire criada há poucos minutos e ainda inativa; todo o resto responde igual
 * ({@code no_recent_signup}: não confirma que um e-mail existe); (3) limite por IP e por e-mail.
 */
@Service
public class DefaultNewOwnerNoticeService implements NewOwnerNoticeService {
  static final int MAX_NOTE = 2000;
  private final ProfilRepository profils;
  private final PlatformSettingsRepository platform;
  private final MailSender mail;
  private final NewOwnerMailComposer composer;
  private final Throttle throttle;
  private final String envRecipient;
  private final Duration fresh;
  private final RateRule perIp;
  private final RateRule perEmail;
  private final Clock clock;

  public DefaultNewOwnerNoticeService(
      ProfilRepository profils,
      PlatformSettingsRepository platform,
      @Qualifier("smtpMailSender") MailSender mail,
      NewOwnerMailComposer composer,
      Throttle throttle,
      NotificationProperties props,
      RateLimitProperties limits,
      Clock clock) {
    this.profils = profils;
    this.platform = platform;
    this.mail = mail;
    this.composer = composer;
    this.throttle = throttle;
    this.envRecipient = props.newOwnerRecipient() == null ? "" : props.newOwnerRecipient().strip();
    this.fresh = Duration.ofMinutes(props.freshSignupMinutes());
    this.perIp = new RateRule(limits.publicNotifyPerHour(), Duration.ofHours(1));
    this.perEmail = new RateRule(3, Duration.ofMinutes(15));
    this.clock = clock;
  }

  @Override
  public NotifyResult notify(String rawEmail, String rawNote, String ip) {
    String email = rawEmail == null ? "" : rawEmail.strip().toLowerCase(Locale.ROOT);
    if (email.isEmpty()) {
      return NotifyResult.reason("missing_email");
    }
    throttle.check("fn-notify-owner-ip", ip == null ? "unknown" : ip, perIp);
    throttle.check("fn-notify-owner-email", email, perEmail);

    Optional<Profil> conta = profils.findByEmail(email).filter(this::isFreshInactiveOwner);
    if (conta.isEmpty()) {
      return NotifyResult.reason("no_recent_signup");
    }
    Optional<Email> to =
        Stream.of(
                platform.newAccountsEmail(),
                Optional.of(envRecipient).filter(s -> !s.isEmpty()),
                platform.superAdminEmail())
            .flatMap(Optional::stream)
            .map(MailBase::email)
            .flatMap(Optional::stream)
            .findFirst();
    if (to.isEmpty()) {
      return NotifyResult.reason("no_recipient");
    }
    String note = rawNote == null ? "" : rawNote.substring(0, Math.min(rawNote.length(), MAX_NOTE));
    return NotifyResult.delivered(mail.send(composer.compose(to.get(), conta.get(), note)));
  }

  private boolean isFreshInactiveOwner(Profil p) {
    Instant limite = clock.instant().minus(fresh);
    return p.type() == TypeCompte.PROPRIETAIRE
        && !p.active()
        && p.createdAt().filter(c -> !c.isBefore(limite)).isPresent();
  }
}
