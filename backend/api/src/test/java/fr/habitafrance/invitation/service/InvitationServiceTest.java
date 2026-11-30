package fr.habitafrance.invitation.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.InvitedAccountService;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.shared.config.AppProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.DevMailOverride;
import fr.habitafrance.shared.mail.LinkFactory;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.model.Email;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class InvitationServiceTest {
  @Mock InvitedAccountService accounts;
  @Mock MailSender mail;

  private final UserId ator = new UserId(UUID.randomUUID());
  private final UserId novo = new UserId(UUID.randomUUID());
  private final OneTimeToken token = new OneTimeToken("tok-convite");

  private DefaultInvitationService service(String devTestEmail) {
    AppProperties app =
        new AppProperties("https://app.habitafrance.fr", List.of(), devTestEmail, false, null);
    return new DefaultInvitationService(
        accounts,
        mail,
        new LinkFactory(app),
        new InvitationMailComposer(),
        new DevMailOverride(app));
  }

  private InviteCommand cmd(Optional<String> mailTo) {
    return new InviteCommand(
        "lea@example.fr",
        Optional.of("Léa <b>"),
        "Mme Martin",
        "proprietaire",
        ator,
        Optional.of("Résidence <i>Soleil</i>"),
        Optional.of("Chambre 3"),
        Optional.of("2026-12-01"),
        mailTo,
        Optional.empty());
  }

  private void conta() {
    when(accounts.create(
            Email.of("lea@example.fr"),
            Optional.of("Léa <b>"),
            Optional.empty(),
            Optional.empty(),
            "Mme Martin",
            "proprietaire",
            ator))
        .thenReturn(
            new InvitedAccount(
                novo, Email.of("lea@example.fr"), Optional.of("Léa <b>"), token, 86_400));
  }

  @Test
  void convite_envia_e_mail_frances_com_bailleur_bien_data_validade_e_link_de_uso_unico() {
    conta();
    when(mail.send(any())).thenReturn(true);

    InviteResult r = service(null).invite(cmd(Optional.empty()));

    assertThat(r.userId()).isEqualTo(novo);
    assertThat(r.emailSent()).isTrue();
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    MailMessage m = cap.getValue();
    assertThat(m.to().value()).isEqualTo("lea@example.fr");
    assertThat(m.subject()).contains("Mme Martin");
    assertThat(m.text())
        .contains("Mme Martin")
        .contains("Chambre 3")
        .contains("1 décembre 2026")
        .contains("Date de l'état des lieux")
        .contains("24 heures")
        .contains("https://app.habitafrance.fr/?ott=tok-convite&k=invite");
    // conteúdo dinâmico escapado no HTML
    assertThat(m.html())
        .contains("Léa &lt;b&gt;")
        .contains("&lt;i&gt;Soleil&lt;/i&gt;")
        .doesNotContain("<b>")
        .doesNotContain("<i>");
    // a senha (aleatória) nunca aparece
    assertThat(m.text() + m.html()).doesNotContainIgnoringCase("mot de passe temporaire");
  }

  @Test
  void data_de_entrada_ausente_ou_invalida_simplesmente_nao_aparece() {
    conta();
    when(mail.send(any())).thenReturn(true);
    InviteCommand semData =
        new InviteCommand(
            "lea@example.fr",
            Optional.of("Léa <b>"),
            "Mme Martin",
            "proprietaire",
            ator,
            Optional.empty(),
            Optional.empty(),
            Optional.of("data-ruim"),
            Optional.empty(),
            Optional.empty());
    service(null).invite(semData);
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().text()).doesNotContain("data-ruim").doesNotContain("Date d'entrée");
  }

  @Test
  void override_de_dev_so_vale_se_for_exatamente_o_endereco_de_teste_do_servidor() {
    conta();
    when(mail.send(any())).thenReturn(true);
    service("Teste@Example.org").invite(cmd(Optional.of("teste@example.ORG")));
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().to().value()).isEqualTo("teste@example.org");
  }

  @Test
  void mail_to_de_atacante_e_ignorado_e_o_link_vai_ao_endereco_real_da_conta() {
    conta();
    when(mail.send(any())).thenReturn(true);
    service("teste@example.org").invite(cmd(Optional.of("atacante@evil.example")));
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().to().value()).isEqualTo("lea@example.fr");
  }

  @Test
  void sem_dev_test_email_configurado_mail_to_nunca_e_honrado() {
    conta();
    when(mail.send(any())).thenReturn(true);
    service("").invite(cmd(Optional.of("qualquer@example.org")));
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().to().value()).isEqualTo("lea@example.fr");
  }

  @Test
  void smtp_fora_nao_derruba_o_convite_apenas_informa_email_sent_false() {
    conta();
    when(mail.send(any())).thenReturn(false);
    assertThat(service(null).invite(cmd(Optional.empty())).emailSent()).isFalse();
  }

  @Test
  void email_invalido_e_422_e_nada_e_criado() {
    InviteCommand ruim =
        new InviteCommand(
            "ruim",
            Optional.empty(),
            "X",
            "proprietaire",
            ator,
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty());
    assertThatThrownBy(() -> service(null).invite(ruim))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> assertThat(e.code()).isEqualTo(ErrorCode.EMAIL_ADDRESS_INVALID));
    verify(accounts, never()).create(any(), any(), any(), any(), any(), any(), any());
  }

  @Test
  void reenvio_gera_novo_link_para_a_mesma_conta() {
    when(accounts.reissue(novo, ator))
        .thenReturn(
            new InvitedAccount(novo, Email.of("lea@example.fr"), Optional.empty(), token, 86_400));
    when(mail.send(any())).thenReturn(true);
    InviteResult r =
        service(null)
            .resend(
                new ResendCommand(novo, ator, "Mme Martin", Optional.empty(), Optional.empty()));
    assertThat(r.userId()).isEqualTo(novo);
    assertThat(r.emailSent()).isTrue();
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(mail).send(cap.capture());
    assertThat(cap.getValue().text()).contains("?ott=tok-convite&k=invite");
  }
}
