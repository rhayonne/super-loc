package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import java.time.Duration;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class PasswordLoginServiceTest {
  @Mock UserRepository users;
  @Mock PasswordHasher hasher;
  @Mock SessionOpener opener;
  @Mock AuditTrail audit;
  @Mock LoginDelay delay;
  @Mock AccountFailureCap cap;
  @Mock AccountUnlockService unlock;

  private DefaultPasswordLoginService service;
  private final ClearPassword senha = new ClearPassword("senhaCorreta1");
  private final IssuedSession sessao = org.mockito.Mockito.mock(IssuedSession.class);

  @BeforeEach
  void cria() {
    service =
        new DefaultPasswordLoginService(
            users, hasher, opener, audit, delay, cap, unlock, Fx.RELOGIO);
  }

  private void assertInvalid(Runnable r) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(
            ApiException.class, e -> assertThat(e.code()).isEqualTo(ErrorCode.INVALID_CREDENTIALS));
  }

  @Test
  void sucesso_zera_falhas_abre_sessao_password_e_audita() {
    AuthUser u = Fx.user();
    when(users.findForLogin(Email.of("jean@example.fr"))).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(sessao);

    assertThat(service.login(" Jean@Example.fr ", senha, Fx.CTX)).isSameAs(sessao);

    verify(users).recordLoginSuccess(u.id());
    verify(audit).record("login_ok", Optional.of(u.id()), Fx.CTX, java.util.Map.of());
  }

  @Test
  void email_inexistente_queima_tempo_e_devolve_o_mesmo_erro() {
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    assertInvalid(() -> service.login("ninguem@example.fr", senha, Fx.CTX));
    verify(hasher).burn(senha);
    verify(hasher, never()).matches(any(), any());
    verify(delay)
        .failure("203.0.113.7", "ninguem@example.fr"); // inexistente conta igual a existente
  }

  @Test
  void email_com_formato_invalido_tambem_e_credencial_invalida() {
    assertInvalid(() -> service.login("nao-e-email", senha, Fx.CTX));
    verify(hasher).burn(senha);
  }

  @Test
  void conta_bloqueada_banida_ou_apagada_e_recusada_mesmo_com_a_senha_certa() {
    AuthUser base = Fx.user();
    for (AuthUser u :
        java.util.List.of(
            Fx.with(
                base,
                Optional.empty(),
                Optional.of(Fx.AGORA.plus(Duration.ofMinutes(5))),
                Optional.empty()),
            Fx.with(
                base,
                Optional.of(Fx.AGORA.plus(Duration.ofDays(1))),
                Optional.empty(),
                Optional.empty()),
            Fx.with(base, Optional.empty(), Optional.empty(), Optional.of(Fx.AGORA)))) {
      when(users.findForLogin(any())).thenReturn(Optional.of(u));
      assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    }
    verify(hasher, never()).matches(any(), any());
    verify(hasher, org.mockito.Mockito.times(3)).burn(senha);
    verify(users, never()).recordLoginSuccess(any());
  }

  @Test
  void banimento_expirado_nao_bloqueia() {
    AuthUser u =
        Fx.with(
            Fx.user(), Optional.of(Fx.AGORA.minusSeconds(1)), Optional.empty(), Optional.empty());
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(sessao);
    assertThat(service.login("jean@example.fr", senha, Fx.CTX)).isSameAs(sessao);
  }

  @Test
  void senha_errada_atrasa_o_par_ip_conta_e_audita_sem_bloquear_a_conta() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(false);
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    verify(delay).failure("203.0.113.7", "jean@example.fr");
    verify(users, never()).ban(any(), any());
    verify(audit)
        .record(
            "login_fail", Optional.of(u.id()), Fx.CTX, java.util.Map.of("reason", "bad_password"));
    verify(users, never()).recordLoginSuccess(any());
  }

  @Test
  void conta_sem_hash_e_tratada_como_credencial_invalida() {
    AuthUser u =
        new AuthUser(
            Fx.user().id(),
            Email.of("jean@example.fr"),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            false,
            Optional.empty(),
            java.util.Map.of(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty());
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    verify(hasher).burn(senha);
  }

  @Test
  void usuario_apagado_entre_a_checagem_e_a_leitura_completa_vira_credencial_invalida() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    when(users.findById(u.id())).thenReturn(Optional.empty());
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
  }

  @Test
  void par_ip_conta_em_espera_e_recusado_com_429_sem_tocar_no_banco_nem_no_hash() {
    org.mockito.Mockito.doThrow(new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, 4L))
        .when(delay)
        .require("203.0.113.7", "jean@example.fr");
    assertThatThrownBy(() -> service.login("jean@example.fr", senha, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(429);
              assertThat(e.retryAfterSeconds()).hasValue(4L);
            });
    verify(users, never()).findForLogin(any());
    verify(hasher, never()).matches(any(), any());
    verify(hasher, never()).burn(any());
  }

  /**
   * E4c / decisão 3: conta em desafio recusa TUDO (inclusive a senha certa), sem gastar hash nem
   * ler o banco.
   */
  @Test
  void conta_em_desafio_recusa_com_o_codigo_proprio_sem_verificar_senha_nem_consultar_o_banco() {
    when(cap.isChallenged("jean@example.fr")).thenReturn(true);
    assertThatThrownBy(() -> service.login("jean@example.fr", senha, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.LOGIN_VERIFICATION_REQUIRED);
              assertThat(e.status()).isEqualTo(403);
            });
    verify(users, never()).findForLogin(any());
    verify(hasher, never()).matches(any(), any());
    verify(hasher, never()).burn(any());
    // o dono que perdeu o 1º e-mail (ou deixou o link vencer) nunca fica sem saída: cada tentativa
    // em
    // desafio pede um NOVO link (em segundo plano; no máx. 1/h por endereço, limite do serviço de
    // envio)
    verify(unlock).sendUnlockLink("jean@example.fr", Fx.CTX);
    verify(cap, never()).clear(any());
    verify(cap, never()).recordFailure(any(), any());
    verify(users, never()).recordLoginSuccess(any());
  }

  @Test
  void toda_falha_conta_para_o_teto_da_conta_exista_ela_ou_nao_e_o_disparo_envia_o_link() {
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    when(cap.recordFailure("ninguem@example.fr", "203.0.113.7")).thenReturn(true);
    assertInvalid(() -> service.login("ninguem@example.fr", senha, Fx.CTX));
    verify(cap).recordFailure("ninguem@example.fr", "203.0.113.7");
    verify(unlock).sendUnlockLink("ninguem@example.fr", Fx.CTX); // o serviço decide se há conta

    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(false);
    when(cap.recordFailure("jean@example.fr", "203.0.113.7")).thenReturn(false);
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    verify(cap).recordFailure("jean@example.fr", "203.0.113.7");
    verify(unlock, never())
        .sendUnlockLink(org.mockito.ArgumentMatchers.eq("jean@example.fr"), any());
  }

  @Test
  void conta_bloqueada_ou_sem_senha_tambem_conta_para_o_teto() {
    when(users.findForLogin(any()))
        .thenReturn(
            Optional.of(
                Fx.with(
                    Fx.user(),
                    Optional.of(Fx.AGORA.plusSeconds(60)),
                    Optional.empty(),
                    Optional.empty())));
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    verify(cap).recordFailure("jean@example.fr", "203.0.113.7");
  }

  @Test
  void sucesso_nao_zera_o_teto_da_conta_so_o_dono_por_e_mail_o_desfaz() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(sessao);
    service.login("jean@example.fr", senha, Fx.CTX);
    verify(cap, never()).clear(any());
    verify(cap, never()).recordFailure(any(), any());
  }

  @Test
  void sucesso_zera_o_atraso_do_par() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(sessao);
    service.login("jean@example.fr", senha, Fx.CTX);
    verify(delay).success("203.0.113.7", "jean@example.fr");
    verify(delay, never()).failure(any(), any());
  }

  @Test
  void email_nao_confirmado_so_e_dito_depois_da_senha_certa_e_nao_abre_sessao() {
    AuthUser base = Fx.user();
    AuthUser u =
        new AuthUser(
            base.id(),
            base.email(),
            base.passwordHash(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            false,
            Optional.empty(),
            base.displayMeta(),
            base.createdAt(),
            base.updatedAt(),
            base.lastSignInAt());
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    // senha ERRADA: erro genérico (nada revela que a conta existe ou está pendente)
    when(hasher.matches(senha, Fx.HASH)).thenReturn(false);
    assertInvalid(() -> service.login("jean@example.fr", senha, Fx.CTX));
    // senha CERTA: aí sim "email_not_confirmed", sem sessão e sem contar como falha
    when(hasher.matches(senha, Fx.HASH)).thenReturn(true);
    assertThatThrownBy(() -> service.login("jean@example.fr", senha, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.EMAIL_NOT_CONFIRMED);
              assertThat(e.status()).isEqualTo(400);
            });
    verify(opener, never()).open(any(), any(), any());
    verify(users, never()).recordLoginSuccess(any());
  }
}
