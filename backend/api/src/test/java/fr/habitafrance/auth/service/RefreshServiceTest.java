package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshOutcome;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenDigest;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class RefreshServiceTest {
  @Mock SessionRepository sessions;
  @Mock UserRepository users;
  @Mock TokenGenerator tokens;
  @Mock SessionOpener opener;
  @Mock AuditTrail audit;

  private final RefreshToken velho = new RefreshToken("velho");
  private final RefreshToken novo = new RefreshToken("novo");

  private DefaultRefreshService service() {
    return new DefaultRefreshService(sessions, users, tokens, opener, audit, Fx.PROPS);
  }

  private RefreshOutcome ok(SessionId s, AuthUser u) {
    return new RefreshOutcome(
        RefreshOutcome.Status.OK,
        Optional.of(s),
        Optional.of(u.id()),
        Optional.of(SessionOrigin.PASSWORD));
  }

  @Test
  void rotaciona_e_devolve_a_sessao_nova_com_a_janela_de_reuso_do_contrato() {
    AuthUser u = Fx.user();
    SessionId sid = new SessionId(UUID.randomUUID());
    IssuedSession esperado = org.mockito.Mockito.mock(IssuedSession.class);
    when(tokens.newRefreshToken()).thenReturn(novo);
    when(sessions.rotate(velho.digest(), novo.digest(), 10)).thenReturn(ok(sid, u));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.continueSession(u, sid, SessionOrigin.PASSWORD, novo)).thenReturn(esperado);
    assertThat(service().refresh(velho, Fx.CTX)).isSameAs(esperado);
  }

  @Test
  void token_desconhecido_vira_refresh_token_not_found() {
    when(tokens.newRefreshToken()).thenReturn(novo);
    when(sessions.rotate(any(TokenDigest.class), any(TokenDigest.class), eq(10)))
        .thenReturn(
            new RefreshOutcome(
                RefreshOutcome.Status.INVALID,
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertThatThrownBy(() -> service().refresh(velho, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.REFRESH_TOKEN_NOT_FOUND));
  }

  @Test
  void reuso_vira_already_used_e_audita_depois_do_commit_sem_abrir_sessao() {
    UUID uid = UUID.randomUUID();
    when(tokens.newRefreshToken()).thenReturn(novo);
    when(sessions.rotate(any(TokenDigest.class), any(TokenDigest.class), eq(10)))
        .thenReturn(
            new RefreshOutcome(
                RefreshOutcome.Status.REUSE,
                Optional.of(new SessionId(UUID.randomUUID())),
                Optional.of(new fr.habitafrance.auth.model.UserId(uid)),
                Optional.of(SessionOrigin.PASSWORD)));
    assertThatThrownBy(() -> service().refresh(velho, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.REFRESH_TOKEN_ALREADY_USED));
    verify(audit).record(eq("refresh_reuse_denied"), any(), eq(Fx.CTX), any());
  }

  @Test
  void usuario_sumiu_depois_da_rotacao_vira_not_found() {
    AuthUser u = Fx.user();
    SessionId sid = new SessionId(UUID.randomUUID());
    when(tokens.newRefreshToken()).thenReturn(novo);
    when(sessions.rotate(any(TokenDigest.class), any(TokenDigest.class), eq(10)))
        .thenReturn(ok(sid, u));
    when(users.findById(u.id())).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service().refresh(velho, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.REFRESH_TOKEN_NOT_FOUND));
  }
}
