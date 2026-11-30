package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.SignupOutcome;
import fr.habitafrance.auth.model.SignupStatus;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.security.MinimumLatency;
import java.time.Clock;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * E4c / decisão 1: o /signup recebe SÓ o e-mail (e metadata permitida). Nenhuma senha existe antes
 * de o dono da caixa confirmar; a resposta continua NEUTRA (nada muda para quem observa se o e-mail
 * existia).
 */
@ExtendWith(MockitoExtension.class)
class SignupServiceTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock TokenGenerator tokens;
  @Mock MailSender mail;
  @Mock AuditTrail audit;

  private final AppProperties app =
      new AppProperties("https://app.habitafrance.fr", List.of(), null, false, null);
  private final Map<String, String> meta = Map.of("full_name", "Jean", "type_code", "proprietaire");
  private final OneTimeToken token = new OneTimeToken("tok-confirmacao");

  private DefaultSignupService service(long pisoMs) {
    return new DefaultSignupService(
        users,
        ott,
        tokens,
        mail,
        new LinkFactory(app),
        new SignupMailComposer(),
        new InMemoryRateLimiter(Clock.systemUTC(), 1000),
        audit,
        Fx.PROPS,
        new MinimumLatency(pisoMs));
  }

  private DefaultSignupService service() {
    return service(0);
  }

  private MailMessage enviado() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    return cap.getValue();
  }

  private static SignupOutcome outcome(SignupStatus s, UserId id) {
    return new SignupOutcome(Optional.ofNullable(id), s);
  }

  @Test
  void conta_nova_nasce_sem_senha_recebe_link_de_confirmacao_e_nenhuma_sessao() {
    UserId id = new UserId(UUID.randomUUID());
    when(users.registerPending(Email.of("jean@example.fr"), meta))
        .thenReturn(outcome(SignupStatus.CREATED, id));
    when(tokens.newOneTimeToken()).thenReturn(token);

    service().signup("Jean@Example.fr", meta, Optional.empty(), Fx.CTX);

    verify(ott)
        .issue(
            id,
            TokenKind.CONFIRMATION,
            token.digest(),
            86_400L,
            Optional.empty(),
            Optional.empty());
    MailMessage m = enviado();
    assertThat(m.to().value()).isEqualTo("jean@example.fr");
    assertThat(m.text())
        .contains("https://app.habitafrance.fr/?ott=tok-confirmacao&k=confirmation")
        .contains("mot de passe");
    verify(audit).record("signup", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void redirect_to_de_origem_nao_permitida_cai_na_raiz_do_app() {
    UserId id = new UserId(UUID.randomUUID());
    when(users.registerPending(any(), any())).thenReturn(outcome(SignupStatus.CREATED, id));
    when(tokens.newOneTimeToken()).thenReturn(token);
    service().signup("a@b.fr", meta, Optional.of("https://evil.example/x"), Fx.CTX);
    assertThat(enviado().text())
        .contains("https://app.habitafrance.fr/?ott=")
        .doesNotContain("evil");
  }

  @Test
  void conta_sem_senha_ainda_pendente_recebe_novo_link_e_nenhuma_senha_e_definida_aqui() {
    UserId id = new UserId(UUID.randomUUID());
    when(users.registerPending(any(), any())).thenReturn(outcome(SignupStatus.PENDING, id));
    when(tokens.newOneTimeToken()).thenReturn(token);

    service().signup("jean@example.fr", meta, Optional.empty(), Fx.CTX);

    verify(ott)
        .issue(
            id,
            TokenKind.CONFIRMATION,
            token.digest(),
            86_400L,
            Optional.empty(),
            Optional.empty());
    assertThat(enviado().text()).contains("k=confirmation");
    verify(users, never())
        .setPassword(any(), any(), any(), org.mockito.ArgumentMatchers.anyBoolean());
    verify(audit).record("signup_resend", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void conta_com_senha_recebe_so_o_aviso_de_que_ja_tem_conta_sem_token_algum() {
    UserId id = new UserId(UUID.randomUUID());
    when(users.registerPending(any(), any())).thenReturn(outcome(SignupStatus.EXISTING, id));

    service().signup("jean@example.fr", meta, Optional.empty(), Fx.CTX); // não lança: neutro

    MailMessage m = enviado();
    assertThat(m.subject()).contains("déjà un compte");
    assertThat(m.text()).contains("Mot de passe oublié").doesNotContain("ott=");
    verifyNoInteractions(ott);
    verify(tokens, never()).newOneTimeToken();
    verify(audit).record("signup_existing", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void corrida_sem_id_conhecido_so_envia_o_aviso() {
    when(users.registerPending(any(), any())).thenReturn(outcome(SignupStatus.EXISTING, null));
    service().signup("jean@example.fr", meta, Optional.empty(), Fx.CTX);
    assertThat(enviado().subject()).contains("déjà un compte");
    verify(audit).record("signup_existing", Optional.empty(), Fx.CTX, Map.of());
  }

  @Test
  void email_invalido_e_422_sem_tocar_no_banco() {
    assertThatThrownBy(() -> service().signup("sem-arroba", meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.EMAIL_ADDRESS_INVALID));
    verifyNoInteractions(users);
  }

  @Test
  void telefone_ja_usado_continua_erro_generico_do_gotrue() {
    when(users.registerPending(any(), any())).thenThrow(new PhoneAlreadyUsedException());
    assertThatThrownBy(() -> service().signup("jean@example.fr", meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.UNEXPECTED_FAILURE);
              assertThat(e.getMessage()).isEqualTo("Database error saving new user");
            });
    verify(mail, never()).send(any());
  }

  @Test
  void limite_por_e_mail_vale_igual_para_conta_nova_ou_existente_anti_bombardeio_de_caixa() {
    when(users.registerPending(any(), any())).thenReturn(outcome(SignupStatus.EXISTING, null));
    DefaultSignupService s = service();
    s.signup("vitima@example.fr", meta, Optional.empty(), Fx.CTX);
    assertThatThrownBy(() -> s.signup("vitima@example.fr", meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT);
              assertThat(e.status()).isEqualTo(429);
            });
    verify(mail, times(1)).send(any());
    s.signup("outro@example.fr", meta, Optional.empty(), Fx.CTX); // outro e-mail não é afetado
  }

  @Test
  void piso_de_latencia_igual_para_conta_nova_e_existente() {
    when(users.registerPending(Email.of("novo@example.fr"), meta))
        .thenReturn(outcome(SignupStatus.CREATED, new UserId(UUID.randomUUID())));
    when(tokens.newOneTimeToken()).thenReturn(token);
    when(users.registerPending(Email.of("velho@example.fr"), meta))
        .thenReturn(outcome(SignupStatus.EXISTING, null));
    DefaultSignupService s = service(80);
    for (String e : new String[] {"novo@example.fr", "velho@example.fr"}) {
      long t0 = System.nanoTime();
      s.signup(e, meta, Optional.empty(), Fx.CTX);
      assertThat((System.nanoTime() - t0) / 1_000_000).as(e).isGreaterThanOrEqualTo(80);
    }
  }

  @Test
  void falha_do_envio_nao_muda_a_resposta() {
    when(users.registerPending(any(), any()))
        .thenReturn(outcome(SignupStatus.CREATED, new UserId(UUID.randomUUID())));
    when(tokens.newOneTimeToken()).thenReturn(token);
    when(mail.send(any())).thenReturn(false);
    service().signup("jean@example.fr", meta, Optional.empty(), Fx.CTX);
    verify(mail).send(any());
    verify(ott).issue(any(), any(), any(), anyLong(), any(), any());
  }
}
