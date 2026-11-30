package fr.habitafrance.shared.security;

import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.error.ProblemWriter;
import fr.habitafrance.shared.ratelimit.RateDecision;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.shared.ratelimit.RateRule;
import fr.habitafrance.shared.web.ClientIpResolver;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.time.Duration;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Limite por IP (contrato § 16.5): login+signup 30/5 min, refresh 150/5 min, redeem 30/5 min. Conta
 * toda requisição (não só as falhas). Em memória: instância única no 1º corte.
 */
public class RateLimitFilter extends OncePerRequestFilter {
  private static final Duration JANELA = Duration.ofMinutes(5);
  private final RateLimiter limiter;
  private final ClientIpResolver ips;
  private final ProblemWriter writer;
  private final RateRule auth;
  private final RateRule refresh;
  private final RateRule redeem;

  public RateLimitFilter(
      RateLimiter limiter, ClientIpResolver ips, ProblemWriter writer, RateLimitProperties p) {
    this.limiter = limiter;
    this.ips = ips;
    this.writer = writer;
    this.auth = new RateRule(p.authPer5min(), JANELA);
    this.refresh = new RateRule(p.refreshPer5min(), JANELA);
    this.redeem = new RateRule(p.redeemPer5min(), JANELA);
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest req, HttpServletResponse res, FilterChain chain)
      throws ServletException, IOException {
    RateDecision d = decide(req);
    if (!d.allowed()) {
      writer.write(
          req, res, new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, d.retryAfterSeconds()));
      return;
    }
    chain.doFilter(req, res);
  }

  private RateDecision decide(HttpServletRequest req) {
    if (!"POST".equals(req.getMethod())) {
      return RateDecision.ok();
    }
    String path = req.getRequestURI();
    String ip = ips.resolve(req);
    if (path.endsWith("/auth/v1/signup")) {
      return limiter.tryAcquire("ip-auth", ip, auth);
    }
    if (path.endsWith("/auth/v1/redeem")) {
      return limiter.tryAcquire("ip-redeem", ip, redeem);
    }
    if (path.endsWith("/auth/v1/token")) {
      return "refresh_token".equals(req.getParameter("grant_type"))
          ? limiter.tryAcquire("ip-refresh", ip, refresh)
          : limiter.tryAcquire("ip-auth", ip, auth);
    }
    return RateDecision.ok();
  }
}
