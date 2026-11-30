package fr.habitafrance.auth.security;

import com.nimbusds.jose.jwk.source.ImmutableSecret;
import fr.habitafrance.auth.model.AccessToken;
import fr.habitafrance.auth.model.IssuedAccess;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.security.AccessTokenVerifier;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2Error;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.core.OAuth2TokenValidatorResult;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.oauth2.jwt.JwtTimestampValidator;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;

/**
 * Emite e verifica o JWT HS256. Chave = bytes UTF-8 do segredo (como o PostgREST a lê). A
 * verificação aceita SOMENTE HS256 e exige: aud=authenticated, role=authenticated, sub e session_id
 * UUID, exp.
 */
public class JwtAccessTokenService implements AccessTokenIssuer, AccessTokenVerifier {
  static final String AUDIENCE = "authenticated";
  private static final Duration TOLERANCIA_RELOGIO = Duration.ofSeconds(5);

  private final JwtEncoder encoder;
  private final JwtDecoder decoder;
  private final int expirySeconds;
  private final Clock clock;

  public JwtAccessTokenService(String secret, int expirySeconds, Clock clock) {
    byte[] bytes = secret == null ? new byte[0] : secret.getBytes(StandardCharsets.UTF_8);
    if (bytes.length < 32) {
      throw new IllegalArgumentException("segredo JWT fraco");
    }
    SecretKey key = new SecretKeySpec(bytes, "HmacSHA256");
    this.encoder = new NimbusJwtEncoder(new ImmutableSecret<>(key));
    NimbusJwtDecoder nimbus =
        NimbusJwtDecoder.withSecretKey(key).macAlgorithm(MacAlgorithm.HS256).build();
    JwtTimestampValidator tempo = new JwtTimestampValidator(TOLERANCIA_RELOGIO);
    tempo.setClock(clock);
    nimbus.setJwtValidator(new DelegatingOAuth2TokenValidator<>(tempo, new ContratoValidator()));
    this.decoder = nimbus;
    this.expirySeconds = expirySeconds;
    this.clock = clock;
  }

  @Override
  public IssuedAccess issue(UserId user, SessionId session, Email email) {
    Instant agora = clock.instant();
    Instant exp = agora.plusSeconds(expirySeconds);
    JwtClaimsSet claims =
        JwtClaimsSet.builder()
            .subject(user.toString())
            .audience(List.of(AUDIENCE))
            .issuedAt(agora)
            .expiresAt(exp)
            .claim("role", "authenticated")
            .claim("session_id", session.toString())
            .claim("email", email.value())
            .build();
    String jwt =
        encoder
            .encode(
                JwtEncoderParameters.from(
                    JwsHeader.with(MacAlgorithm.HS256).type("JWT").build(), claims))
            .getTokenValue();
    return new IssuedAccess(new AccessToken(jwt), expirySeconds, exp.getEpochSecond());
  }

  @Override
  public Optional<AuthenticatedPrincipal> verify(String token) {
    if (token == null || token.isBlank()) {
      return Optional.empty();
    }
    try {
      Jwt jwt = decoder.decode(token);
      return Optional.of(
          new AuthenticatedPrincipal(
              UUID.fromString(jwt.getSubject()),
              UUID.fromString(jwt.getClaimAsString("session_id")),
              jwt.getExpiresAt()));
    } catch (JwtException | IllegalArgumentException e) {
      return Optional.empty();
    }
  }

  /** aud, role, sub e session_id: o que o contrato exige além de assinatura e validade. */
  private static final class ContratoValidator implements OAuth2TokenValidator<Jwt> {
    private static final OAuth2Error ERRO =
        new OAuth2Error("invalid_token", "claims fora do contrato", null);

    @Override
    public OAuth2TokenValidatorResult validate(Jwt jwt) {
      boolean ok =
          jwt.getAudience() != null
              && jwt.getAudience().contains(AUDIENCE)
              && "authenticated".equals(jwt.getClaimAsString("role"))
              && ehUuid(jwt.getSubject())
              && ehUuid(jwt.getClaimAsString("session_id"));
      return ok ? OAuth2TokenValidatorResult.success() : OAuth2TokenValidatorResult.failure(ERRO);
    }

    private static boolean ehUuid(String v) {
      try {
        UUID.fromString(v);
        return true;
      } catch (IllegalArgumentException | NullPointerException e) {
        return false;
      }
    }
  }
}
