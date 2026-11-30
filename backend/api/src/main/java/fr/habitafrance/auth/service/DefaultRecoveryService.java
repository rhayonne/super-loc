package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import fr.habitafrance.shared.ratelimit.RateDecision;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.security.MinimumLatency;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Anti-enumeração: o limite por e-mail vale tenha a conta existido ou não; o e-mail sai em segundo
 * plano (o tempo de resposta não depende do SMTP); conta inexistente/banida não envia nada e
 * responde igual.
 */
@Service
public class DefaultRecoveryService implements RecoveryService {
  private static final RateRule POR_EMAIL_60S = new RateRule(1, Duration.ofSeconds(60));
  private static final RateRule POR_EMAIL_1H = new RateRule(3, Duration.ofHours(1));
  private static final RateRule POR_IP_1H = new RateRule(10, Duration.ofHours(1));

  private final UserRepository users;
  private final OneTimeTokenRepository ott;
  private final TokenGenerator tokens;
  private final MailSender mail;
  private final LinkFactory links;
  private final RecoveryMailComposer composer;
  private final RateLimiter limiter;
  private final AuditTrail audit;
  private final Clock clock;
  private final long ttlSeconds;
  private final MinimumLatency latency;

  public DefaultRecoveryService(
      UserRepository users,
      OneTimeTokenRepository ott,
      TokenGenerator tokens,
      @Qualifier("backgroundMailSender") MailSender mail,
      LinkFactory links,
      RecoveryMailComposer composer,
      RateLimiter limiter,
      AuditTrail audit,
      AuthProperties props,
      @Qualifier("recoveryLatency") MinimumLatency latency,
      Clock clock) {
    this.users = users;
    this.ott = ott;
    this.tokens = tokens;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.limiter = limiter;
    this.audit = audit;
    this.clock = clock;
    this.ttlSeconds = props.activationLinkTtlSeconds();
    this.latency = latency;
  }

  @Override
  public void recover(String rawEmail, Optional<String> redirectTo, ClientContext ctx) {
    long inicio = System.nanoTime();
    process(rawEmail, redirectTo, ctx);
    latency.await(
        inicio); // mesmo tempo com ou sem conta (anti-enumeração por tempo); 429 sai antes, sem
    // espera
  }

  private void process(String rawEmail, Optional<String> redirectTo, ClientContext ctx) {
    if (ctx.ip() != null) {
      exige(limiter.tryAcquire("recover-ip", ctx.ip(), POR_IP_1H));
    }
    Email email;
    try {
      email = Email.of(rawEmail);
    } catch (InvalidEmailException e) {
      return; // resposta neutra: nada a fazer
    }
    exige(limiter.tryAcquire("recover-email-60s", email.value(), POR_EMAIL_60S));
    exige(limiter.tryAcquire("recover-email-1h", email.value(), POR_EMAIL_1H));

    OneTimeToken token =
        tokens.newOneTimeToken(); // sempre gerado: o trabalho é o mesmo exista a conta ou não
    Optional<AuthUser> user =
        users.findForLogin(email).filter(u -> !u.isDeleted() && !u.isBanned(clock.instant()));
    if (user.isEmpty()) {
      return;
    }
    ott.issue(
        user.get().id(),
        TokenKind.RECOVERY,
        token.digest(),
        ttlSeconds,
        Optional.empty(),
        Optional.empty());
    String link = links.build(redirectTo, token.value(), TokenKind.RECOVERY.code());
    mail.send(composer.compose(email, link, ttlSeconds));
    audit.record("recover", Optional.of(user.get().id()), ctx, Map.of());
  }

  private static void exige(RateDecision d) {
    if (!d.allowed()) {
      throw new ApiException(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT, d.retryAfterSeconds());
    }
  }
}
