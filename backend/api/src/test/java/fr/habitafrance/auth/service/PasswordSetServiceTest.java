package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionInfo;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/** E4c: a PRIMEIRA senha só nasce numa sessão LIMITADA (link de confirmação), uma única vez. */
@ExtendWith(MockitoExtension.class)
class PasswordSetServiceTest {
  @Mock SessionRepository sessions;
  @Mock UserRepository users;
  @Mock PasswordHasher hasher;
  @Mock SessionOpener opener;
  @Mock AuditTrail audit;

  private final AuthenticatedPrincipal quem =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  private final UserId uid = new UserId(quem.userId());
  private final SessionId sid = new SessionId(quem.sessionId());
  private final ClearPassword senha = new ClearPassword("PrimeiraSenha#2026");

  private DefaultPasswordSetService service() {
    return new DefaultPasswordSetService(
        new SessionGuard(sessions), sessions, users, hasher, opener, audit);
  }

  private void sessaoLimitada(SessionOrigin origem) {
    when(sessions.isValidForSetup(sid, uid)).thenReturn(true);
    when(sessions.info(sid))
        .thenReturn(
            Optional.of(new SessionInfo(uid, origem, Fx.AGORA, Fx.AGORA.plusSeconds(1800), true)));
  }

  private void assertCode(Runnable r, ErrorCode code) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo(code));
  }

  @Test
  void define_a_primeira_senha_revoga_a_limitada_e_abre_uma_sessao_normal() {
    sessaoLimitada(SessionOrigin.CONFIRMATION);
    PasswordHash hash = Fx.HASH;
    when(hasher.hash(senha)).thenReturn(hash);
    when(users.setFirstPassword(uid, sid, hash)).thenReturn(true);
    AuthUser u = Fx.user(uid);
    when(users.findById(uid)).thenReturn(Optional.of(u));
    IssuedSession nova = org.mockito.Mockito.mock(IssuedSession.class);
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(nova);

    assertThat(service().set(quem, senha, Fx.CTX)).isSameAs(nova);

    verify(audit).record("password_first_set", Optional.of(uid), Fx.CTX, Map.of());
  }

  @Test
  void senha_fraca_e_422_antes_de_tudo() {
    assertCode(
        () -> service().set(quem, new ClearPassword("curta"), Fx.CTX), ErrorCode.WEAK_PASSWORD);
    verifyNoInteractions(sessions, users, hasher, opener);
  }

  @Test
  void sessao_invalida_ou_revogada_e_403_session_not_found() {
    when(sessions.isValidForSetup(sid, uid)).thenReturn(false);
    assertCode(() -> service().set(quem, senha, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
    verify(hasher, never()).hash(any());
  }

  @Test
  void sessao_normal_nao_define_a_primeira_senha_e_o_hash_nem_e_calculado() {
    sessaoLimitada(SessionOrigin.PASSWORD);
    assertCode(() -> service().set(quem, senha, Fx.CTX), ErrorCode.FORBIDDEN);
    verify(hasher, never()).hash(any());
    verify(users, never()).setFirstPassword(any(), any(), any());
  }

  @Test
  void sessao_sem_registro_de_origem_e_403() {
    when(sessions.isValidForSetup(sid, uid)).thenReturn(true);
    when(sessions.info(sid)).thenReturn(Optional.empty());
    assertCode(() -> service().set(quem, senha, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
  }

  @Test
  void o_banco_recusa_conta_que_ja_tem_senha_ou_e_mail_nao_confirmado_403_e_nada_abre() {
    sessaoLimitada(SessionOrigin.CONFIRMATION);
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.setFirstPassword(uid, sid, Fx.HASH)).thenReturn(false);
    assertCode(() -> service().set(quem, senha, Fx.CTX), ErrorCode.FORBIDDEN);
    verifyNoInteractions(opener);
    verify(audit).record("password_first_set_denied", Optional.of(uid), Fx.CTX, Map.of());
  }

  @Test
  void usuario_some_entre_a_gravacao_e_a_leitura_e_session_not_found() {
    sessaoLimitada(SessionOrigin.CONFIRMATION);
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.setFirstPassword(uid, sid, Fx.HASH)).thenReturn(true);
    when(users.findById(uid)).thenReturn(Optional.empty());
    assertCode(() -> service().set(quem, senha, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
  }
}
