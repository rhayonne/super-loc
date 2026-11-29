package fr.habitafrance.shared.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.List;
import org.springframework.http.HttpHeaders;
import org.springframework.security.authentication.AbstractAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Lê {@code Authorization: Bearer}. Token inválido NÃO falha aqui (o supabase_flutter manda a anon
 * key como Bearer nas rotas públicas): só deixa a requisição anônima; as rotas protegidas respondem
 * 401. Revogação (sessão/ban/delete) é checada pelos serviços (SessionGuard), não aqui.
 */
public class BearerTokenFilter extends OncePerRequestFilter {
  private static final String PREFIXO = "Bearer ";
  private final AccessTokenVerifier verifier;

  public BearerTokenFilter(AccessTokenVerifier verifier) {
    this.verifier = verifier;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest req, HttpServletResponse res, FilterChain chain)
      throws ServletException, IOException {
    String cab = req.getHeader(HttpHeaders.AUTHORIZATION);
    if (cab != null && cab.startsWith(PREFIXO)) {
      verifier
          .verify(cab.substring(PREFIXO.length()).strip())
          .ifPresent(p -> SecurityContextHolder.getContext().setAuthentication(new Autenticado(p)));
    }
    chain.doFilter(req, res);
  }

  /** Autenticação já verificada; o "principal" é o record (userId, sessionId). */
  static final class Autenticado extends AbstractAuthenticationToken {
    private final transient AuthenticatedPrincipal principal;

    Autenticado(AuthenticatedPrincipal principal) {
      super(List.of(new SimpleGrantedAuthority("ROLE_AUTHENTICATED")));
      this.principal = principal;
      setAuthenticated(true);
    }

    @Override
    public Object getCredentials() {
      return "";
    }

    @Override
    public Object getPrincipal() {
      return principal;
    }
  }
}
