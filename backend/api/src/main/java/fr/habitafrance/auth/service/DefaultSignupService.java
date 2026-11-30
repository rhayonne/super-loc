package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.PasswordRules;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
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
import java.time.Clock;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;

/**
 * A lista branca de metadata (type_code só locataire/proprietaire) é aplicada pelo banco em
 * create_user. Anti-enumeração: o hash da senha é calculado SEMPRE antes de tocar no banco, os dois
 * caminhos (novo / já existe) respondem igual, o e-mail sai em segundo plano e há um piso de
 * latência. Anti-bombardeio: no máximo 1 e-mail/60 s e 3/h por endereço (429 igual para qualquer
 * endereço, exista ou não).
 *
 * <p>Conta que existe mas nunca foi confirmada: o ÚLTIMO cadastro define a senha e o link é
 * reenviado (senão o dono do e-mail ficaria sem como confirmar). Risco residual documentado: quem
 * cadastrar o e-mail de outra pessoa pode fixar a senha até o dono confirmar.
 */
@Service
public class DefaultSignupService implements SignupService {
  private static final RateRule POR_EMAIL_60S = new RateRule(1, Duration.ofSeconds(60));
  private static final RateRule POR_EMAIL_1H = new RateRule(3, Duration.ofHours(1));

  private final UserRepository users;
  private final OneTimeTokenRepository ott;
  private final PasswordHasher hasher;
  private final TokenGenerator tokens;
  private final MailSender mail;
  private final LinkFactory links;
  private final SignupMailComposer composer;
  private final RateLimiter limiter;
  private final AuditTrail audit;
  private final long ttlSeconds;
  private final MinimumLatency latency;
  private final Clock clock;

  public DefaultSignupService(
      UserRepository users,
      OneTimeTokenRepository ott,
      PasswordHasher hasher,
      TokenGenerator tokens,
      @Qualifier("backgroundMailSender") MailSender mail,
      LinkFactory links,
      SignupMailComposer composer,
      RateLimiter limiter,
      AuditTrail audit,
      AuthProperties props,
      @Qualifier("signupLatency") MinimumLatency latency,
      Clock clock) {
    this.users = users;
    this.ott = ott;
    this.hasher = hasher;
    this.tokens = tokens;
    this.mail = mail;
    this.links = links;
    this.composer = composer;
    this.limiter = limiter;
    this.audit = audit;
    this.ttlSeconds = props.activationLinkTtlSeconds();
    this.latency = latency;
    this.clock = clock;
  }

  @Override
  public void signup(
      String rawEmail,
      ClearPassword password,
      Map<String, String> meta,
      Optional<String> redirectTo,
      ClientContext ctx) {
    long inicio = System.nanoTime();
    List<String> motivos = PasswordRules.violations(password);
    if (!motivos.isEmpty()) {
      throw new ApiException(
          ErrorCode.WEAK_PASSWORD, Map.of("weak_password", Map.of("reasons", motivos)));
    }
    Email email;
    try {
      email = Email.of(rawEmail);
    } catch (InvalidEmailException e) {
      throw new ApiException(ErrorCode.EMAIL_ADDRESS_INVALID);
    }
    exige(limiter.tryAcquire("signup-email-60s", email.value(), POR_EMAIL_60S));
    exige(limiter.tryAcquire("signup-email-1h", email.value(), POR_EMAIL_1H));

    PasswordHash hash =
        hasher.hash(password); // antes de tocar no banco: mesmo custo nos 2 caminhos
    try {
      UserId id = users.createUnconfirmed(email, hash, meta);
      sendConfirmation(id, email, redirectTo);
      audit.record("signup", Optional.of(id), ctx, Map.of());
    } catch (EmailAlreadyRegisteredException e) {
      alreadyRegistered(email, hash, redirectTo, ctx);
    } catch (PhoneAlreadyUsedException e) {
      throw new ApiException(ErrorCode.UNEXPECTED_FAILURE, "Database error saving new user");
    }
    latency.await(inicio);
  }

  private void alreadyRegistered(
      Email email, PasswordHash hash, Optional<String> redirectTo, ClientContext ctx) {
    Optional<AuthUser> existing = users.findForLogin(email);
    Optional<AuthUser> unconfirmed =
        existing.filter(
            u -> u.emailConfirmedAt().isEmpty() && !u.isDeleted() && !u.isBanned(clock.instant()));
    if (unconfirmed.isPresent()) {
      UserId id = unconfirmed.get().id();
      users.setPassword(id, hash, Optional.empty(), false);
      sendConfirmation(id, email, redirectTo);
      audit.record("signup_resend", Optional.of(id), ctx, Map.of());
      return;
    }
    mail.send(composer.alreadyRegistered(email, links.root(redirectTo)));
    audit.record("signup_existing", existing.map(AuthUser::id), ctx, Map.of());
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
