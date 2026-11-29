package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ProfileUpdate;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.model.SessionId;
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

@ExtendWith(MockitoExtension.class)
class SessionServicesTest {
  @Mock SessionRepository sessions;
  @Mock UserRepository users;
  @Mock AuditTrail audit;

  private final AuthenticatedPrincipal quem =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  private final UserId uid = new UserId(quem.userId());
  private final SessionId sid = new SessionId(quem.sessionId());

  private void assertCode(Runnable r, ErrorCode code) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo(code));
  }

  // --- SessionGuard
  @Test
  void guard_aceita_sessao_valida_e_recusa_com_403_session_not_found_caso_contrario() {
    SessionGuard guard = new SessionGuard(sessions);
    when(sessions.isValid(sid, uid)).thenReturn(true, false);
    guard.requireValid(quem);
    assertCode(() -> guard.requireValid(quem), ErrorCode.SESSION_NOT_FOUND);
  }

  // --- CurrentUserService
  @Test
  void get_user_devolve_o_usuario_da_sessao_valida() {
    AuthUser u = Fx.user(uid);
    when(sessions.isValid(sid, uid)).thenReturn(true);
    when(users.findById(uid)).thenReturn(Optional.of(u));
    assertThat(new DefaultCurrentUserService(new SessionGuard(sessions), users).current(quem))
        .isEqualTo(u);
  }

  @Test
  void get_user_com_sessao_morta_ou_usuario_apagado_e_session_not_found() {
    DefaultCurrentUserService svc =
        new DefaultCurrentUserService(new SessionGuard(sessions), users);
    when(sessions.isValid(sid, uid)).thenReturn(false, true);
    assertCode(() -> svc.current(quem), ErrorCode.SESSION_NOT_FOUND);
    when(users.findById(uid)).thenReturn(Optional.empty());
    assertCode(() -> svc.current(quem), ErrorCode.SESSION_NOT_FOUND);
  }

  @Test
  void put_user_so_repassa_data_e_recusa_senha_e_email() {
    DefaultCurrentUserService svc =
        new DefaultCurrentUserService(new SessionGuard(sessions), users);
    AuthUser u = Fx.user(uid);
    when(sessions.isValid(sid, uid)).thenReturn(true);
    when(users.findById(uid)).thenReturn(Optional.of(u));
    Map<String, String> data =
        Map.of("full_name", "Novo Nome", "needs_completion", "false", "type_code", "super_admin");

    assertThat(svc.update(quem, new ProfileUpdate(data, false, false))).isEqualTo(u);
    verify(users).updateProfile(uid, data); // o banco só aplica full_name (testado em IT)

    assertCode(
        () -> svc.update(quem, new ProfileUpdate(Map.of(), true, false)),
        ErrorCode.REAUTHENTICATION_NEEDED);
    assertCode(
        () -> svc.update(quem, new ProfileUpdate(Map.of(), false, true)),
        ErrorCode.VALIDATION_FAILED);
  }

  // --- LogoutService
  @Test
  void logout_revoga_conforme_o_escopo_e_audita() {
    DefaultLogoutService svc = new DefaultLogoutService(sessions, audit);
    when(sessions.revoke(uid, Optional.of(sid), RevokeScope.LOCAL, "logout")).thenReturn(1);
    svc.logout(quem, RevokeScope.LOCAL, Fx.CTX);
    verify(audit).record("logout", Optional.of(uid), Fx.CTX, Map.of("scope", "local"));
  }

  @Test
  void logout_de_sessao_ja_morta_e_idempotente() {
    DefaultLogoutService svc = new DefaultLogoutService(sessions, audit);
    when(sessions.revoke(uid, Optional.of(sid), RevokeScope.GLOBAL, "logout")).thenReturn(0);
    svc.logout(quem, RevokeScope.GLOBAL, Fx.CTX);
    verify(audit, never()).record(any(), any(), any(), any());
  }
}
