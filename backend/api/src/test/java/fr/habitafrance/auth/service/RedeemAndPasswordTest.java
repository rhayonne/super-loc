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
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.OttRedemption;
import fr.habitafrance.auth.model.RedeemResult;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionInfo;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.SessionRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.time.Duration;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class RedeemAndPasswordTest {
  @Mock OneTimeTokenRepository ott;
  @Mock UserRepository users;
  @Mock SessionRepository sessions;
  @Mock SessionOpener opener;
  @Mock PasswordHasher hasher;
  @Mock AuditTrail audit;
  @Mock LoginDelay delay;
  @Mock AccountFailureCap cap;

  private final AuthenticatedPrincipal quem =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());
  private final UserId uid = new UserId(quem.userId());
  private final SessionId sid = new SessionId(quem.sessionId());
  private final ClearPassword nova = new ClearPassword("novaSenhaForte1");
  private final ClearPassword atual = new ClearPassword("senhaAtual123");

  private void assertCode(Runnable r, ErrorCode code) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo(code));
  }

  // --- Redeem
  @Test
  void redeem_valido_abre_sessao_com_a_origem_do_tipo_e_informa_needs_completion() {
    OneTimeToken t = new OneTimeToken("ott");
    AuthUser u = Fx.needingCompletion(Fx.user());
    IssuedSession s = org.mockito.Mockito.mock(IssuedSession.class);
    when(ott.redeem(t.digest(), Optional.of(TokenKind.INVITE)))
        .thenReturn(Optional.of(new OttRedemption(u.id(), TokenKind.INVITE, true)));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.INVITE, Fx.CTX)).thenReturn(s);

    RedeemResult r =
        new DefaultRedeemService(ott, users, opener, audit, cap)
            .redeem(t, Optional.of(TokenKind.INVITE), Fx.CTX);

    assertThat(r.session()).isSameAs(s);
    assertThat(r.kind()).isEqualTo(TokenKind.INVITE);
    assertThat(r.needsCompletion()).isTrue();
    verify(audit).record("redeem", Optional.of(u.id()), Fx.CTX, Map.of("kind", "invite"));
  }

  @Test
  void redeem_recusado_tem_mensagem_unica_otp_expired() {
    OneTimeToken t = new OneTimeToken("ott");
    when(ott.redeem(t.digest(), Optional.empty())).thenReturn(Optional.empty());
    assertCode(
        () ->
            new DefaultRedeemService(ott, users, opener, audit, cap)
                .redeem(t, Optional.empty(), Fx.CTX),
        ErrorCode.OTP_EXPIRED);
  }

  @Test
  void redeem_com_usuario_inexistente_apos_consumir_e_otp_expired() {
    OneTimeToken t = new OneTimeToken("ott");
    UserId x = new UserId(UUID.randomUUID());
    when(ott.redeem(t.digest(), Optional.empty()))
        .thenReturn(Optional.of(new OttRedemption(x, TokenKind.RECOVERY, false)));
    when(users.findById(x)).thenReturn(Optional.empty());
    assertCode(
        () ->
            new DefaultRedeemService(ott, users, opener, audit, cap)
                .redeem(t, Optional.empty(), Fx.CTX),
        ErrorCode.OTP_EXPIRED);
  }

  // --- E4c: confirmação (sessão limitada), desbloqueio e limpeza do teto
  @Test
  void link_de_confirmacao_de_conta_sem_senha_abre_a_sessao_LIMITADA() {
    OneTimeToken t = new OneTimeToken("ott");
    AuthUser u = semSenha(Fx.user());
    IssuedSession s = org.mockito.Mockito.mock(IssuedSession.class);
    when(ott.redeem(t.digest(), Optional.of(TokenKind.CONFIRMATION)))
        .thenReturn(Optional.of(new OttRedemption(u.id(), TokenKind.CONFIRMATION, false)));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.CONFIRMATION, Fx.CTX)).thenReturn(s);

    RedeemResult r =
        new DefaultRedeemService(ott, users, opener, audit, cap)
            .redeem(t, Optional.of(TokenKind.CONFIRMATION), Fx.CTX);

    assertThat(r.session()).isSameAs(s);
    assertThat(r.kind()).isEqualTo(TokenKind.CONFIRMATION);
    verify(cap, never()).clear(any());
  }

  @Test
  void link_de_confirmacao_velho_de_conta_que_ja_tem_senha_e_recusado_sem_abrir_sessao() {
    OneTimeToken t = new OneTimeToken("ott");
    AuthUser u = Fx.user(); // já tem senha
    when(ott.redeem(t.digest(), Optional.empty()))
        .thenReturn(Optional.of(new OttRedemption(u.id(), TokenKind.CONFIRMATION, false)));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    assertCode(
        () ->
            new DefaultRedeemService(ott, users, opener, audit, cap)
                .redeem(t, Optional.empty(), Fx.CTX),
        ErrorCode.OTP_EXPIRED);
    verify(opener, never()).open(any(), any(), any());
  }

  @Test
  void link_de_desbloqueio_abre_sessao_normal_e_limpa_o_teto_da_conta() {
    OneTimeToken t = new OneTimeToken("ott");
    AuthUser u = Fx.user();
    IssuedSession s = org.mockito.Mockito.mock(IssuedSession.class);
    when(ott.redeem(t.digest(), Optional.of(TokenKind.LOGIN_UNLOCK)))
        .thenReturn(Optional.of(new OttRedemption(u.id(), TokenKind.LOGIN_UNLOCK, false)));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.PASSWORD, Fx.CTX)).thenReturn(s);

    new DefaultRedeemService(ott, users, opener, audit, cap)
        .redeem(t, Optional.of(TokenKind.LOGIN_UNLOCK), Fx.CTX);

    verify(cap).clear("jean@example.fr");
    verify(audit).record("redeem", Optional.of(u.id()), Fx.CTX, Map.of("kind", "login_unlock"));
  }

  @Test
  void link_de_recuperacao_tambem_prova_a_caixa_e_limpa_o_teto() {
    OneTimeToken t = new OneTimeToken("ott");
    AuthUser u = Fx.user();
    IssuedSession s = org.mockito.Mockito.mock(IssuedSession.class);
    when(ott.redeem(t.digest(), Optional.empty()))
        .thenReturn(Optional.of(new OttRedemption(u.id(), TokenKind.RECOVERY, false)));
    when(users.findById(u.id())).thenReturn(Optional.of(u));
    when(opener.open(u, SessionOrigin.RECOVERY, Fx.CTX)).thenReturn(s);
    new DefaultRedeemService(ott, users, opener, audit, cap).redeem(t, Optional.empty(), Fx.CTX);
    verify(cap).clear("jean@example.fr");
  }

  private static AuthUser semSenha(AuthUser b) {
    return new AuthUser(
        b.id(),
        b.email(),
        Optional.empty(),
        Optional.empty(),
        Optional.empty(),
        Optional.empty(),
        false,
        Optional.of(Fx.AGORA),
        b.displayMeta(),
        b.createdAt(),
        b.updatedAt(),
        b.lastSignInAt());
  }

  // --- PasswordChange
  private DefaultPasswordChangeService change() {
    return new DefaultPasswordChangeService(
        new SessionGuard(sessions), sessions, users, hasher, audit, delay, Fx.RELOGIO);
  }

  private void sessao(SessionOrigin origem, Duration idade) {
    when(sessions.isValid(sid, uid)).thenReturn(true);
    when(sessions.info(sid))
        .thenReturn(
            Optional.of(
                new SessionInfo(
                    uid, origem, Fx.AGORA.minus(idade), Fx.AGORA.plusSeconds(1000), true)));
  }

  @Test
  void troca_com_senha_atual_correta_revoga_outras_sessoes_e_nao_zera_needs_completion() {
    AuthUser u = Fx.user(uid);
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(2));
    when(users.findById(uid)).thenReturn(Optional.of(u));
    when(hasher.matches(atual, Fx.HASH)).thenReturn(true);
    when(hasher.matches(nova, Fx.HASH)).thenReturn(false);
    when(hasher.hash(nova)).thenReturn(Fx.HASH);

    change().change(quem, Optional.of(atual), nova, Fx.CTX);

    verify(users).setPassword(uid, Fx.HASH, Optional.of(sid), false);
    verify(audit).record("password_change", Optional.of(uid), Fx.CTX, Map.of());
  }

  @Test
  void sem_senha_atual_em_sessao_normal_exige_reautenticacao() {
    sessao(SessionOrigin.PASSWORD, Duration.ofMinutes(1));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    assertCode(
        () -> change().change(quem, Optional.empty(), nova, Fx.CTX),
        ErrorCode.REAUTHENTICATION_NEEDED);
    verify(users, never())
        .setPassword(any(), any(), any(), org.mockito.ArgumentMatchers.anyBoolean());
  }

  @Test
  void senha_atual_errada_e_invalid_credentials_e_conta_como_falha_de_login() {
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    AuthUser u = Fx.user(uid);
    when(users.findById(uid)).thenReturn(Optional.of(u));
    when(hasher.matches(atual, Fx.HASH)).thenReturn(false);
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX),
        ErrorCode.INVALID_CREDENTIALS);
    verify(delay).failure("203.0.113.7", "jean@example.fr");
    verify(users, never())
        .setPassword(any(), any(), any(), org.mockito.ArgumentMatchers.anyBoolean());
  }

  @Test
  void conta_bloqueada_nao_serve_de_oraculo_de_senha_atual() {
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    AuthUser u =
        Fx.with(
            Fx.user(uid),
            Optional.empty(),
            Optional.of(Fx.AGORA.plusSeconds(60)),
            Optional.empty());
    when(users.findById(uid)).thenReturn(Optional.of(u));
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX),
        ErrorCode.INVALID_CREDENTIALS);
    verify(hasher, never()).matches(any(), any());
  }

  @Test
  void par_ip_conta_em_espera_nao_serve_de_oraculo_nem_chega_a_verificar_a_senha() {
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    org.mockito.Mockito.doThrow(new ApiException(ErrorCode.OVER_REQUEST_RATE_LIMIT, 8L))
        .when(delay)
        .require("203.0.113.7", "jean@example.fr");
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX),
        ErrorCode.OVER_REQUEST_RATE_LIMIT);
    verify(hasher, never()).matches(any(), any());
  }

  @Test
  void senha_atual_certa_zera_o_atraso_do_par() {
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    when(hasher.matches(atual, Fx.HASH)).thenReturn(true);
    when(hasher.matches(nova, Fx.HASH)).thenReturn(false);
    when(hasher.hash(nova)).thenReturn(Fx.HASH);
    change().change(quem, Optional.of(atual), nova, Fx.CTX);
    verify(delay).success("203.0.113.7", "jean@example.fr");
  }

  @Test
  void senha_igual_a_anterior_e_same_password() {
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    when(hasher.matches(atual, Fx.HASH)).thenReturn(true);
    when(hasher.matches(nova, Fx.HASH)).thenReturn(true);
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX), ErrorCode.SAME_PASSWORD);
  }

  @Test
  void senha_fraca_e_weak_password() {
    assertCode(
        () -> change().change(quem, Optional.of(atual), new ClearPassword("curta"), Fx.CTX),
        ErrorCode.WEAK_PASSWORD);
  }

  @Test
  void sessao_de_convite_recente_dispensa_a_atual_e_zera_needs_completion() {
    AuthUser u = Fx.needingCompletion(Fx.user(uid));
    sessao(SessionOrigin.INVITE, Duration.ofMinutes(5));
    when(users.findById(uid)).thenReturn(Optional.of(u));
    when(hasher.matches(nova, Fx.HASH)).thenReturn(false);
    when(hasher.hash(nova)).thenReturn(Fx.HASH);
    change().change(quem, Optional.empty(), nova, Fx.CTX);
    verify(users).setPassword(uid, Fx.HASH, Optional.of(sid), true);
  }

  @Test
  void sessao_de_recovery_recente_dispensa_a_atual_mas_nao_zera_needs_completion() {
    sessao(SessionOrigin.RECOVERY, Duration.ofMinutes(5));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    when(hasher.matches(nova, Fx.HASH)).thenReturn(false);
    when(hasher.hash(nova)).thenReturn(Fx.HASH);
    change().change(quem, Optional.empty(), nova, Fx.CTX);
    verify(users).setPassword(uid, Fx.HASH, Optional.of(sid), false);
  }

  @Test
  void sessao_de_convite_com_mais_de_15_minutos_volta_a_exigir_a_senha_atual() {
    sessao(SessionOrigin.INVITE, Duration.ofMinutes(16));
    when(users.findById(uid)).thenReturn(Optional.of(Fx.user(uid)));
    assertCode(
        () -> change().change(quem, Optional.empty(), nova, Fx.CTX),
        ErrorCode.REAUTHENTICATION_NEEDED);
  }

  @Test
  void sessao_invalida_ou_usuario_sumido_e_session_not_found() {
    when(sessions.isValid(sid, uid)).thenReturn(false);
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
    when(sessions.isValid(sid, uid)).thenReturn(true);
    when(sessions.info(sid)).thenReturn(Optional.empty());
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
    sessao(SessionOrigin.PASSWORD, Duration.ofDays(1));
    when(users.findById(uid)).thenReturn(Optional.empty());
    assertCode(
        () -> change().change(quem, Optional.of(atual), nova, Fx.CTX), ErrorCode.SESSION_NOT_FOUND);
    verify(hasher, never()).hash(any());
  }
}
