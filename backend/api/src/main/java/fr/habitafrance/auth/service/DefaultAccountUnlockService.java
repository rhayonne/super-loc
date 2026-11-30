package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.shared.ratelimit.RateRule;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.Executor;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * Tudo roda em segundo plano (thread virtual): a requisição que dispara o desafio responde igual
 * exista a conta ou não. Link só para a caixa REAL (o {@code mailTo} de dev não existe aqui) e no
 * máximo 1 por hora por endereço (o disparo já é raro: uma vez até o dono desfazer).
 */
@Service
public class DefaultAccountUnlockService implements AccountUnlockService {
  private static final Logger LOG = LoggerFactory.getLogger(DefaultAccountUnlockService.class);
  private static final RateRule POR_EMAIL_1H = new RateRule(1, Duration.ofHours(1));

  private final UserRepository users;
  private final OneTimeTokenRepository ott;
  private final TokenGenerator tokens;
  private final MailSender mail;
  private final LinkFactory links;
  private final LoginUnlockMailComposer composer;
  private final RateLimiter limiter;
  private final AuditTrail audit;
  private final long ttlSeconds;
  private final Executor executor;
  private final Clock clock;

  public DefaultAccountUnlockService(
      UserRepository users,
      OneTimeTokenRepository ott,
      TokenGenerator tokens,
      @Qualifier("backgroundMailSender") MailSender mail,
      LinkFactory links,
      LoginUnlockMailComposer composer,
      RateLimiter limiter,
      AuditTrail audit,
      AuthProperties props,
      @Qualifier("backgroundExecutor") Executor executor,
      Clock clock) {
    this.users = users;
    this.ott = ott;
    this.tokens = tokens;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.limiter = limiter;
    this.audit = audit;
    this.ttlSeconds = props.activationLinkTtlSeconds();
    this.executor = executor;
    this.clock = clock;
  }

  @Override
  public void sendUnlockLink(String account, ClientContext ctx) {
    executor.execute(
        () -> {
          try {
            send(account, ctx);
          } catch (RuntimeException e) {
            LOG.warn("falha ao enviar o link de desbloqueio ({})", e.getClass().getSimpleName());
          }
        });
  }

  private void send(String account, ClientContext ctx) {
    Email email;
    try {
      email = Email.of(account);
    } catch (InvalidEmailException e) {
      return;
    }
    Optional<AuthUser> user =
        users
            .findForLogin(email)
            .filter(u -> u.canLogIn(clock.instant()) && u.passwordHash().isPresent());
    if (user.isEmpty()
        || !limiter.tryAcquire("unlock-email-1h", email.value(), POR_EMAIL_1H).allowed()) {
      return;
    }
    OneTimeToken token = tokens.newOneTimeToken();
    ott.issue(
        user.get().id(),
        TokenKind.LOGIN_UNLOCK,
        token.digest(),
        ttlSeconds,
        Optional.empty(),
        Optional.empty());
    String link = links.build(Optional.empty(), token.value(), TokenKind.LOGIN_UNLOCK.code());
    mail.send(composer.compose(email, link, ttlSeconds));
    audit.record("login_challenged", Optional.of(user.get().id()), ctx, Map.of());
  }
}
