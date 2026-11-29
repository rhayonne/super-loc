package fr.habitafrance.shared.security;

import java.util.Optional;

/**
 * Porta: verifica criptograficamente um JWT de acesso (assinatura, aud, exp, claims). Vazio =
 * recusado.
 */
public interface AccessTokenVerifier {
  Optional<AuthenticatedPrincipal> verify(String token);
}
