package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import java.time.Clock;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.Executor;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

/**
 * E4c / decisão 3: o link de desbloqueio vai SÓ à caixa real da conta, em segundo plano (a
 * requisição que disparou o desafio gasta o mesmo tempo com ou sem conta), no máximo 1 por hora por
 * endereço.
 */
@ExtendWith(MockitoExtension.class)
class AccountUnlockServiceTest {
  @Mock UserRepository users;
  @Mock OneTimeTokenRepository ott;
  @Mock TokenGenerator tokens;
  @Mock MailSender mail;
  @Mock AuditTrail audit;

  private final List<Runnable> fila = new ArrayList<>();
  private final Executor executor = fila::add; // captura: nada roda na thread da requisição
  private final AppProperties app =
      new AppProperties("https://app.habitafrance.fr", List.of(), "dev@teste.fr", false, null);
  private final OneTimeToken token = new OneTimeToken("tok-unlock");

  private DefaultAccountUnlockService service() {
    return new DefaultAccountUnlockService(
        users,
        ott,
        tokens,
        mail,
        new LinkFactory(app),
        new LoginUnlockMailComposer(),
        new InMemoryRateLimiter(Clock.systemUTC(), 1000),
        audit,
        Fx.PROPS,
        executor,
        Fx.RELOGIO);
  }

  private void roda() {
    new ArrayList<>(fila).forEach(Runnable::run);
    fila.clear();
  }

  @Test
  void a_requisicao_so_enfileira_o_trabalho_nada_acontece_na_thread_dela() {
    service().sendUnlockLink("jean@example.fr", Fx.CTX);
    assertThat(fila).hasSize(1);
    verifyNoInteractions(users, ott, mail, tokens);
  }

  @Test
  void conta_existente_recebe_link_de_uso_unico_na_caixa_real_sem_ip_nem_senha() {
    AuthUser u = Fx.user();
    when(users.findForLogin(Email.of("jean@example.fr"))).thenReturn(Optional.of(u));
    when(tokens.newOneTimeToken()).thenReturn(token);
    service().sendUnlockLink(" Jean@Example.fr ", Fx.CTX);
    roda();

    verify(ott)
        .issue(
            u.id(),
            TokenKind.LOGIN_UNLOCK,
            token.digest(),
            86_400L,
            Optional.empty(),
            Optional.empty());
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    MailMessage m = cap.getValue();
    assertThat(m.to().value()).isEqualTo("jean@example.fr"); // nunca o DEV_TEST_EMAIL
    assertThat(m.text()).contains("https://app.habitafrance.fr/?ott=tok-unlock&k=login_unlock");
    assertThat(m.text() + m.html()).doesNotContain(Fx.CTX.ip());
    verify(audit).record("login_challenged", Optional.of(u.id()), Fx.CTX, Map.of());
  }

  @Test
  void conta_inexistente_banida_ou_sem_senha_nao_recebe_nada_e_o_resto_e_igual() {
    when(users.findForLogin(any())).thenReturn(Optional.empty());
    service().sendUnlockLink("ninguem@example.fr", Fx.CTX);
    service().sendUnlockLink("nao-e-email", Fx.CTX);
    roda();

    AuthUser u = Fx.user();
    AuthUser banida =
        Fx.with(u, Optional.of(Fx.AGORA.plusSeconds(60)), Optional.empty(), Optional.empty());
    when(users.findForLogin(Email.of("banida@example.fr"))).thenReturn(Optional.of(banida));
    service().sendUnlockLink("banida@example.fr", Fx.CTX);
    AuthUser semSenha =
        new AuthUser(
            u.id(),
            u.email(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            false,
            u.emailConfirmedAt(),
            u.displayMeta(),
            u.createdAt(),
            u.updatedAt(),
            u.lastSignInAt());
    when(users.findForLogin(Email.of("pendente@example.fr"))).thenReturn(Optional.of(semSenha));
    service().sendUnlockLink("pendente@example.fr", Fx.CTX);
    roda();

    verify(ott, never()).issue(any(), any(), any(), anyLong(), any(), any());
    verify(mail, never()).send(any());
  }

  @Test
  void no_maximo_um_link_por_hora_por_endereco() {
    when(users.findForLogin(any())).thenReturn(Optional.of(Fx.user()));
    when(tokens.newOneTimeToken()).thenReturn(token);
    DefaultAccountUnlockService s = service();
    s.sendUnlockLink("jean@example.fr", Fx.CTX);
    s.sendUnlockLink("jean@example.fr", Fx.CTX);
    roda();
    verify(mail, org.mockito.Mockito.times(1)).send(any());
  }

  @Test
  void falha_no_banco_ou_no_smtp_nunca_escapa_da_thread_de_fundo() {
    when(users.findForLogin(any())).thenThrow(new IllegalStateException("db fora"));
    service().sendUnlockLink("jean@example.fr", Fx.CTX);
    roda(); // não lança
    verify(mail, never()).send(any());
  }
}
