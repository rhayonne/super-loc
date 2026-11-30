package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AccessToken;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.IssuedAccess;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.support.Fx;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class SessionOpenerTest {
  @Mock SessionRepository sessions;
  @Mock TokenGenerator tokens;
  @Mock AccessTokenIssuer issuer;

  @Test
  void abre_sessao_com_ttl_absoluto_de_30_dias_e_so_o_hash_do_refresh_vai_ao_banco() {
    AuthUser user = Fx.user();
    RefreshToken refresh = new RefreshToken("refresh-em-claro");
    SessionId sid = new SessionId(UUID.randomUUID());
    when(tokens.newRefreshToken()).thenReturn(refresh);
    when(sessions.create(
            eq(user.id()),
            eq(SessionOrigin.SIGNUP),
            eq(2_592_000L),
            any(TokenDigest.class),
            eq(Fx.CTX)))
        .thenReturn(sid);
    when(issuer.issue(user.id(), sid, user.email()))
        .thenReturn(new IssuedAccess(new AccessToken("jwt"), 900, 1_800_000_000L));

    IssuedSession s =
        new SessionOpener(sessions, tokens, issuer, Fx.PROPS, Fx.PROTECTION)
            .open(user, SessionOrigin.SIGNUP, Fx.CTX);

    verify(sessions).create(user.id(), SessionOrigin.SIGNUP, 2_592_000L, refresh.digest(), Fx.CTX);
    assertThat(s.refreshToken()).isEqualTo(refresh);
    assertThat(s.expiresIn()).isEqualTo(900);
    assertThat(s.expiresAt()).isEqualTo(1_800_000_000L);
    assertThat(s.sessionId()).isEqualTo(sid);
    assertThat(s.origin()).isEqualTo(SessionOrigin.SIGNUP);
  }

  /** E4c: a sessão do link de confirmação é CURTA (30 min), não os 30 dias de uma sessão normal. */
  @Test
  void sessao_limitada_de_confirmacao_tem_ttl_curto() {
    AuthUser user = Fx.user();
    RefreshToken refresh = new RefreshToken("refresh-em-claro");
    SessionId sid = new SessionId(UUID.randomUUID());
    when(tokens.newRefreshToken()).thenReturn(refresh);
    when(sessions.create(user.id(), SessionOrigin.CONFIRMATION, 1_800L, refresh.digest(), Fx.CTX))
        .thenReturn(sid);
    when(issuer.issue(user.id(), sid, user.email()))
        .thenReturn(new IssuedAccess(new AccessToken("jwt"), 900, 1_800_000_000L));
    IssuedSession s =
        new SessionOpener(sessions, tokens, issuer, Fx.PROPS, Fx.PROTECTION)
            .open(user, SessionOrigin.CONFIRMATION, Fx.CTX);
    assertThat(s.origin()).isEqualTo(SessionOrigin.CONFIRMATION);
    verify(sessions)
        .create(user.id(), SessionOrigin.CONFIRMATION, 1_800L, refresh.digest(), Fx.CTX);
  }

  @Test
  void rotacao_reaproveita_a_sessao_e_emite_novo_access() {
    AuthUser user = Fx.user();
    SessionId sid = new SessionId(UUID.randomUUID());
    RefreshToken novo = new RefreshToken("novo");
    when(issuer.issue(user.id(), sid, user.email()))
        .thenReturn(new IssuedAccess(new AccessToken("jwt2"), 900, 5L));
    IssuedSession s =
        new SessionOpener(sessions, tokens, issuer, Fx.PROPS, Fx.PROTECTION)
            .continueSession(user, sid, SessionOrigin.PASSWORD, novo);
    assertThat(s.accessToken().value()).isEqualTo("jwt2");
    assertThat(s.refreshToken()).isEqualTo(novo);
  }
}
