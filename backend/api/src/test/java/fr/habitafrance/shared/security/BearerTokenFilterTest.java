package fr.habitafrance.shared.security;

import static org.assertj.core.api.Assertions.assertThat;

import jakarta.servlet.FilterChain;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;

class BearerTokenFilterTest {
  private final UUID usuario = UUID.randomUUID();
  private final UUID sessao = UUID.randomUUID();
  private final AccessTokenVerifier verifier =
      token ->
          "bom".equals(token)
              ? Optional.of(new AuthenticatedPrincipal(usuario, sessao))
              : Optional.empty();
  private final BearerTokenFilter filter = new BearerTokenFilter(verifier);
  private boolean seguiu;
  private final FilterChain chain = (req, res) -> seguiu = true;

  @AfterEach
  void limpa() {
    SecurityContextHolder.clearContext();
  }

  private Authentication roda(String cabecalho) throws Exception {
    MockHttpServletRequest req = new MockHttpServletRequest();
    if (cabecalho != null) {
      req.addHeader("Authorization", cabecalho);
    }
    SecurityContextHolder.clearContext();
    filter.doFilter(req, new MockHttpServletResponse(), chain);
    return SecurityContextHolder.getContext().getAuthentication();
  }

  @Test
  void token_valido_autentica_com_o_principal_e_papel_authenticated() throws Exception {
    Authentication a = roda("Bearer bom");
    assertThat(a.isAuthenticated()).isTrue();
    assertThat(a.getPrincipal()).isEqualTo(new AuthenticatedPrincipal(usuario, sessao));
    assertThat(a.getCredentials()).isEqualTo("");
    assertThat(a.getAuthorities()).extracting("authority").containsExactly("ROLE_AUTHENTICATED");
    assertThat(seguiu).isTrue();
  }

  @Test
  void token_ruim_ausente_ou_outro_esquema_deixa_anonimo_e_segue_a_cadeia() throws Exception {
    for (String h : new String[] {"Bearer ruim", null, "Basic abc", "Bearer "}) {
      seguiu = false;
      assertThat(roda(h)).isNull();
      assertThat(seguiu).isTrue();
    }
  }
}
