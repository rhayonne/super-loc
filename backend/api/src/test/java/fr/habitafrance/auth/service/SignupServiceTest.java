package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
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
 * Decisão 30/11: /signup NEUTRO (nada muda para quem observa se o e-mail já existia) e e-mail
 * confirmado ANTES do primeiro login (link de uso único).
 */
@ExtendWith(MockitoExtension.class)
class SignupServiceTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock PasswordHasher hasher;
  @Mock TokenGenerator tokens;
  @Mock MailSender mail;
  @Mock AuditTrail audit;

  private final AppProperties app =
      new AppProperties("https://app.habitafrance.fr", List.of(), null, false, null);
  private final ClearPassword senha = new ClearPassword("senhaSegura1");
  private final Map<String, String> meta = Map.of("full_name", "Jean", "type_code", "proprietaire");
  private final OneTimeToken token = new OneTimeToken("tok-confirmacao");

  private DefaultSignupService service(long pisoMs) {
    return new DefaultSignupService(
        users,
        ott,
        hasher,
        tokens,
        mail,
        new LinkFactory(app),
        new SignupMailComposer(),
        new InMemoryRateLimiter(Clock.systemUTC(), 1000),
        audit,
        Fx.PROPS,
        new MinimumLatency(pisoMs),
        Fx.RELOGIO);
  }

  private DefaultSignupService service() {
    return service(0);
  }

  private MailMessage enviado() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    return cap.getValue();
  }

  @Test
  void conta_nova_nasce_sem_confirmacao_recebe_token_de_confirmacao_por_e_mail_e_nao_abre_sessao() {
    UserId id = new UserId(UUID.randomUUID());
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(Email.of("jean@example.fr"), Fx.HASH, meta)).thenReturn(id);
    when(tokens.newOneTimeToken()).thenReturn(token);

    service().signup("Jean@Example.fr", senha, meta, Optional.empty(), Fx.CTX);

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
        .contains("https://app.habitafrance.fr/?ott=tok-confirmacao&k=confirmation");
    assertThat(m.text() + m.html()).doesNotContain("senhaSegura1");
    verify(audit).record("signup", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void redirect_to_de_origem_nao_permitida_cai_na_raiz_do_app() {
    UserId id = new UserId(UUID.randomUUID());
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any())).thenReturn(id);
    when(tokens.newOneTimeToken()).thenReturn(token);
    service().signup("a@b.fr", senha, meta, Optional.of("https://evil.example/x"), Fx.CTX);
    assertThat(enviado().text())
        .contains("https://app.habitafrance.fr/?ott=")
        .doesNotContain("evil");
  }

  @Test
  void conta_ja_confirmada_recebe_o_aviso_de_que_ja_tem_conta_sem_token_e_sem_mexer_na_senha() {
    UserId id = new UserId(UUID.randomUUID());
    AuthUser existente = Fx.user(id); // confirmada
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any()))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(Email.of("jean@example.fr"))).thenReturn(Optional.of(existente));

    service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX); // não lança: neutro

    MailMessage m = enviado();
    assertThat(m.subject()).contains("déjà un compte");
    assertThat(m.text()).contains("Mot de passe oublié").doesNotContain("ott=");
    verify(ott, never())
        .issue(any(), any(), any(), org.mockito.ArgumentMatchers.anyLong(), any(), any());
    verify(users, never()).setPassword(any(), any(), any(), anyBoolean());
    verify(audit).record("signup_existing", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void conta_existente_ainda_nao_confirmada_recebe_novo_link_e_o_ultimo_cadastro_define_a_senha() {
    UserId id = new UserId(UUID.randomUUID());
    AuthUser base = Fx.user(id);
    AuthUser pendente =
        new AuthUser(
            id,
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
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any()))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(Email.of("jean@example.fr"))).thenReturn(Optional.of(pendente));
    when(tokens.newOneTimeToken()).thenReturn(token);

    service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX);

    verify(users).setPassword(id, Fx.HASH, Optional.empty(), false);
    verify(ott)
        .issue(
            id,
            TokenKind.CONFIRMATION,
            token.digest(),
            86_400L,
            Optional.empty(),
            Optional.empty());
    assertThat(enviado().text()).contains("k=confirmation");
    verify(audit).record("signup_resend", Optional.of(id), Fx.CTX, Map.of());
  }

  @Test
  void conta_existente_apagada_ou_banida_nao_ganha_link_so_o_aviso() {
    UserId id = new UserId(UUID.randomUUID());
    AuthUser base = Fx.user(id);
    AuthUser banida =
        new AuthUser(
            id,
            base.email(),
            base.passwordHash(),
            Optional.of(Fx.AGORA.plusSeconds(3600)),
            Optional.empty(),
            Optional.empty(),
            false,
            Optional.empty(),
            base.displayMeta(),
            base.createdAt(),
            base.updatedAt(),
            base.lastSignInAt());
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any()))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(any())).thenReturn(Optional.of(banida));
    service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX);
    assertThat(enviado().subject()).contains("déjà un compte");
    verify(users, never()).setPassword(any(), any(), any(), anyBoolean());
  }

  @Test
  void corrida_entre_o_erro_de_duplicado_e_a_leitura_so_envia_o_aviso() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any()))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX);
    assertThat(enviado().subject()).contains("déjà un compte");
    verify(audit).record("signup_existing", Optional.empty(), Fx.CTX, Map.of());
  }

  @Test
  void senha_fraca_e_email_invalido_continuam_422_sem_hash_nem_banco() {
    assertThatThrownBy(
            () ->
                service()
                    .signup("a@b.fr", new ClearPassword("curta"), meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.WEAK_PASSWORD);
              assertThat(e.extras()).containsKey("weak_password");
            });
    assertThatThrownBy(() -> service().signup("sem-arroba", senha, meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.EMAIL_ADDRESS_INVALID));
    verify(hasher, never()).hash(any());
    verify(users, never()).createUnconfirmed(any(), any(), any());
  }

  @Test
  void telefone_ja_usado_continua_erro_generico_do_gotrue() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any())).thenThrow(new PhoneAlreadyUsedException());
    assertThatThrownBy(
            () -> service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX))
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
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any()))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    DefaultSignupService s = service();
    s.signup("vitima@example.fr", senha, meta, Optional.empty(), Fx.CTX);
    assertThatThrownBy(() -> s.signup("vitima@example.fr", senha, meta, Optional.empty(), Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.code()).isEqualTo(ErrorCode.OVER_EMAIL_SEND_RATE_LIMIT);
              assertThat(e.status()).isEqualTo(429);
            });
    verify(mail, org.mockito.Mockito.times(1)).send(any());
    // outro e-mail não é afetado
    s.signup("outro@example.fr", senha, meta, Optional.empty(), Fx.CTX);
  }

  @Test
  void piso_de_latencia_igual_para_conta_nova_e_existente() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(Email.of("novo@example.fr"), Fx.HASH, meta))
        .thenReturn(new UserId(UUID.randomUUID()));
    when(tokens.newOneTimeToken()).thenReturn(token);
    when(users.createUnconfirmed(Email.of("velho@example.fr"), Fx.HASH, meta))
        .thenThrow(new EmailAlreadyRegisteredException());
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    DefaultSignupService s = service(80);
    for (String e : new String[] {"novo@example.fr", "velho@example.fr"}) {
      long t0 = System.nanoTime();
      s.signup(e, senha, meta, Optional.empty(), Fx.CTX);
      assertThat((System.nanoTime() - t0) / 1_000_000).as(e).isGreaterThanOrEqualTo(80);
    }
  }

  @Test
  void falha_do_envio_nao_muda_a_resposta() {
    when(hasher.hash(senha)).thenReturn(Fx.HASH);
    when(users.createUnconfirmed(any(), any(), any())).thenReturn(new UserId(UUID.randomUUID()));
    when(tokens.newOneTimeToken()).thenReturn(token);
    when(mail.send(any())).thenReturn(false);
    service().signup("jean@example.fr", senha, meta, Optional.empty(), Fx.CTX);
    verify(mail).send(any());
  }
}
