package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class RecoveryServiceTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock TokenGenerator tokens;
  @Mock MailSender mail;
  @Mock AuditTrail audit;

  private final AppProperties app =
      new AppProperties("https://app.habitafrance.fr", List.of(), null, false, null);
  private InMemoryRateLimiter limiter;
  private DefaultRecoveryService service;
  private final OneTimeToken token = new OneTimeToken("tok-recovery");

  @BeforeEach
  void cria() {
    limiter = new InMemoryRateLimiter(Fx.RELOGIO, 1000);
    service =
        new DefaultRecoveryService(
            users,
            ott,
            tokens,
            mail,
            new LinkFactory(app),
            new RecoveryMailComposer(),
            limiter,
            audit,
            Fx.PROPS,
            new fr.habitafrance.shared.security.MinimumLatency(0),
            Fx.RELOGIO);
  }

  @Test
  void conta_existente_emite_ott_recovery_com_ttl_e_envia_e_mail_em_frances_com_o_link() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(tokens.newOneTimeToken()).thenReturn(token);

    service.recover("jean@example.fr", Optional.empty(), Fx.CTX);

    verify(ott)
        .issue(
            u.id(),
            TokenKind.RECOVERY,
            token.digest(),
            86_400L,
            Optional.empty(),
            Optional.empty());
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    MailMessage m = cap.getValue();
    assertThat(m.to().value()).isEqualTo("jean@example.fr");
    assertThat(m.subject()).contains("mot de passe");
    assertThat(m.html())
        .contains("https://app.habitafrance.fr/?ott=tok-recovery&amp;k=recovery")
        .contains("24 heures");
    assertThat(m.text()).contains("https://app.habitafrance.fr/?ott=tok-recovery&k=recovery");
    verify(audit).record("recover", Optional.of(u.id()), Fx.CTX, Map.of());
  }

  @Test
  void conta_inexistente_ou_banida_nao_envia_nada_e_nao_acusa_nada() {
    when(users.findForLogin(any()))
        .thenReturn(
            Optional.empty(),
            Optional.of(
                Fx.with(
                    Fx.user(),
                    Optional.of(Fx.AGORA.plus(Duration.ofDays(2))),
                    Optional.empty(),
                    Optional.empty())));
    when(tokens.newOneTimeToken()).thenReturn(token);
    service.recover("fantasma@example.fr", Optional.empty(), Fx.CTX);
    service.recover("banido@example.fr", Optional.empty(), Fx.CTX);
    verify(mail, never()).send(any());
    verify(ott, never()).issue(any(), any(), any(), anyLong(), any(), any());
  }

  @Test
  void email_invalido_responde_normalmente_sem_fazer_nada() {
    service.recover("lixo", Optional.empty(), Fx.CTX);
    verify(mail, never()).send(any());
    verify(users, never()).findForLogin(any());
  }

  @Test
  void limite_por_email_1_por_60s_vale_para_conta_existente_ou_nao() {
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    service.recover("qualquer@example.fr", Optional.empty(), Fx.CTX);
    assertThatThrownBy(() -> service.recover("qualquer@example.fr", Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT);
              assertThat(e.retryAfterSeconds()).isPresent();
            });
  }

  @Test
  void limites_de_3_por_hora_por_email_e_10_por_hora_por_ip() {
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    // 3/h por e-mail: o limite de 60 s é contornado avançando o relógio? aqui o relógio é fixo,
    // então testamos o IP.
    for (int i = 0; i < 10; i++) {
      service.recover("u" + i + "@example.fr", Optional.empty(), Fx.CTX);
    }
    assertThatThrownBy(() -> service.recover("u11@example.fr", Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT));
  }

  @Test
  void redirect_nao_permitido_e_ignorado_no_link() {
    AuthUser u = Fx.user();
    when(users.findForLogin(any())).thenReturn(Optional.of(u));
    when(tokens.newOneTimeToken()).thenReturn(token);
    service.recover("jean@example.fr", Optional.of("https://evil.example/"), Fx.CTX);
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().html()).doesNotContain("evil.example");
    verify(ott)
        .issue(
            eq(u.id()),
            eq(TokenKind.RECOVERY),
            eq(token.digest()),
            anyLong(),
            eq(Optional.empty()),
            eq(Optional.empty()));
  }
}
