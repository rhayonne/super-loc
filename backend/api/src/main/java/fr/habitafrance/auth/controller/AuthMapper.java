package fr.habitafrance.auth.controller;

import fr.habitafrance.auth.dto.RedeemResponse;
import fr.habitafrance.auth.dto.SessionResponse;
import fr.habitafrance.auth.dto.UserResponse;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RedeemResult;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/** Modelo -> DTO (mapeamento é papel do controller; o DTO nunca expõe o modelo). */
final class AuthMapper {
  private AuthMapper() {}

  static UserResponse user(AuthUser u) {
    Map<String, Object> meta = new LinkedHashMap<>();
    u.displayMeta().forEach(meta::put);
    meta.put("needs_completion", u.needsCompletion()); // vem da COLUNA, só leitura
    meta.put("email_verified", true);
    String confirmado = iso(u.emailConfirmedAt());
    return new UserResponse(
        u.id().toString(),
        "authenticated",
        "authenticated",
        u.email().value(),
        confirmado,
        confirmado,
        "",
        iso(u.lastSignInAt()),
        Map.of("provider", "email", "providers", List.of("email")),
        meta,
        List.of(),
        iso(u.createdAt()),
        iso(u.updatedAt()),
        false);
  }

  /** Usuário de fachada do /signup neutro: id aleatório, sem metadata, sem sessão. */
  static UserResponse pendingSignup(String email) {
    String agora = Instant.now().toString();
    return new UserResponse(
        java.util.UUID.randomUUID().toString(),
        "authenticated",
        "authenticated",
        email == null ? "" : email.strip().toLowerCase(java.util.Locale.ROOT),
        null,
        null,
        "",
        null,
        Map.of("provider", "email", "providers", List.of("email")),
        Map.of(),
        List.of(),
        agora,
        agora,
        false);
  }

  static SessionResponse session(IssuedSession s) {
    return new SessionResponse(
        s.accessToken().value(),
        "bearer",
        s.expiresIn(),
        s.expiresAt(),
        s.refreshToken().value(),
        user(s.user()));
  }

  static RedeemResponse redeem(RedeemResult r) {
    IssuedSession s = r.session();
    return new RedeemResponse(
        s.accessToken().value(),
        "bearer",
        s.expiresIn(),
        s.expiresAt(),
        s.refreshToken().value(),
        user(s.user()),
        r.kind().code(),
        r.needsCompletion(),
        s.origin().isSetupOnly());
  }

  private static String iso(Optional<Instant> t) {
    return t.map(Instant::toString).orElse(null);
  }
}
