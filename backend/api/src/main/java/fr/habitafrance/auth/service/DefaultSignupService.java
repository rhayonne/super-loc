package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.SignupOutcome;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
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
import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * A lista branca de metadata (type_code só locataire/proprietaire) é aplicada pelo banco. O
 * cadastro NÃO recebe nem calcula senha: ninguém consegue fixar a senha da conta de outra pessoa (a
 * senha só nasce depois do clique no link enviado à caixa do dono). Anti-enumeração: os caminhos
 * (novo / sem senha / já existe) respondem igual, o e-mail sai em segundo plano e há um piso de
 * latência. Anti-bombardeio: no máximo 1 e-mail/60 s e 3/h por endereço (429 igual para qualquer
 * endereço, exista ou não).
 */
@Service
public class DefaultSignupService implements SignupService {
  private static final RateRule POR_EMAIL_60S = new RateRule(1, Duration.ofSeconds(60));
  private static final RateRule POR_EMAIL_1H = new RateRule(3, Duration.ofHours(1));

  private final UserRepository users;
  private final OneTimeTokenRepository ott;
  private final TokenGenerator tokens;
  private final MailSender mail;
  private final LinkFactory links;
  private final SignupMailComposer composer;
  private final RateLimiter limiter;
  private final AuditTrail audit;
  private final long ttlSeconds;
  private final MinimumLatency latency;

  public DefaultSignupService(
      UserRepository users,
      OneTimeTokenRepository ott,
      TokenGenerator tokens,
      @Qualifier("backgroundMailSender") MailSender mail,
      LinkFactory links,
      SignupMailComposer composer,
      RateLimiter limiter,
      AuditTrail audit,
      AuthProperties props,
      @Qualifier("signupLatency") MinimumLatency latency) {
    this.users = users;
    this.ott = ott;
    this.tokens = tokens;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.limiter = limiter;
    this.audit = audit;
    this.ttlSeconds = props.activationLinkTtlSeconds();
    this.latency = latency;
  }

  @Override
  public void signup(
      String rawEmail, Map<String, String> meta, Optional<String> redirectTo, ClientContext ctx) {
    long inicio = System.nanoTime();
    Email email;
    try {
      email = Email.of(rawEmail);
    } catch (InvalidEmailException e) {
      throw new ApiException(ErrorCode.EMAIL_ADDRESS_INVALID);
    }
    exige(limiter.tryAcquire("signup-email-60s", email.value(), POR_EMAIL_60S));
    exige(limiter.tryAcquire("signup-email-1h", email.value(), POR_EMAIL_1H));

    SignupOutcome outcome;
    try {
      outcome = users.registerPending(email, meta);
    } catch (PhoneAlreadyUsedException e) {
      throw new ApiException(ErrorCode.UNEXPECTED_FAILURE, "Database error saving new user");
    }
    switch (outcome.status()) {
      case CREATED -> {
        sendConfirmation(outcome.userId().orElseThrow(), email, redirectTo);
        audit.record("signup", outcome.userId(), ctx, Map.of());
      }
      case PENDING -> {
        sendConfirmation(outcome.userId().orElseThrow(), email, redirectTo);
        audit.record("signup_resend", outcome.userId(), ctx, Map.of());
      }
      case EXISTING -> {
        mail.send(composer.alreadyRegistered(email, links.root(redirectTo)));
        audit.record("signup_existing", outcome.userId(), ctx, Map.of());
      }
    }
    latency.await(inicio);
  }

  private void sendConfirmation(UserId id, Email email, Optional<String> redirectTo) {
    OneTimeToken token = tokens.newOneTimeToken();
    ott.issue(
        id, TokenKind.CONFIRMATION, token.digest(), ttlSeconds, Optional.empty(), Optional.empty());
    String link = links.build(redirectTo, token.value(), TokenKind.CONFIRMATION.code());
    mail.send(composer.confirmation(email, link, ttlSeconds));
  }

  private static void exige(RateDecision d) {
    if (!d.allowed()) {
      throw new ApiException(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT, d.retryAfterSeconds());
    }
  }
}
