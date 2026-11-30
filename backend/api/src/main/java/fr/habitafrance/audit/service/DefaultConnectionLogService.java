package fr.habitafrance.audit.service;

import fr.habitafrance.audit.model.UserAgentInfo;
import fr.habitafrance.audit.repository.ConnectionLogRepository;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.service.CallerResolver;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Duration;
import java.util.Optional;
import org.springframework.stereotype.Service;

@Service
public class DefaultConnectionLogService implements ConnectionLogService {
  private static final int MAX_TIMEZONE = 64;
  private final CallerResolver callers;
  private final ConnectionLogRepository logs;
  private final Throttle throttle;
  private final RateRule perUser;

  public DefaultConnectionLogService(
      CallerResolver callers,
      ConnectionLogRepository logs,
      Throttle throttle,
      RateLimitProperties props) {
    this.callers = callers;
    this.logs = logs;
    this.throttle = throttle;
    this.perUser = new RateRule(props.functionsPerMinute(), Duration.ofMinutes(1));
  }

  @Override
  public void record(AuthenticatedPrincipal who, Optional<String> timezone, ClientContext ctx) {
    Appelant caller = callers.resolve(who);
    throttle.check("fn-log-connection", caller.id().toString(), perUser);
    UserAgentInfo ua = UserAgentInfo.parse(ctx.userAgent());
    String tz =
        timezone
            .map(String::strip)
            .map(t -> t.length() > MAX_TIMEZONE ? t.substring(0, MAX_TIMEZONE) : t)
            .filter(t -> !t.isEmpty())
            .orElse(null);
    logs.write(
        caller.id(),
        caller.email(),
        ctx.ip() == null ? "unknown" : ctx.ip(),
        ctx.userAgent() == null ? "" : ctx.userAgent(),
        ua.device(),
        ua.browser(),
        tz);
  }
}
