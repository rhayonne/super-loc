package fr.habitafrance.invitation.http;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.atLeastOnce;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.invitation.model.InviteCommand;
import fr.habitafrance.invitation.model.InviteResult;
import fr.habitafrance.invitation.model.ResendCommand;
import fr.habitafrance.invitation.service.InvitationService;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

/** T13 + T5: convite de ponta a ponta (serviço real + banco real + HTTP). */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class InvitationFlowIT {
  @MockitoBean(name = "smtpMailSender")
  MailSender smtp;

  @MockitoBean(name = "backgroundMailSender")
  MailSender bg;

  @Autowired InvitationService invitations;
  @Autowired UserRepository users;
  @Autowired MockMvc mvc;
  @Autowired RateLimiter limiter;
  @Autowired fr.habitafrance.auth.service.LoginDelay loginDelay;
  private final List<UserId> criados = new ArrayList<>();
  private static final UserId BAILLEUR = new UserId(UUID.randomUUID());

  @BeforeEach
  void antes() {
    limiter.reset();
    loginDelay.reset();
    when(smtp.send(any())).thenReturn(true);
  }

  @AfterEach
  void limpa() {
    criados.forEach(users::delete);
  }

  private InviteCommand convite(String email) {
    return new InviteCommand(
        email,
        Optional.of("Léa Martin"),
        "Mme Dupont",
        "proprietaire",
        BAILLEUR,
        Optional.of("Résidence Soleil"),
        Optional.of("Chambre 2"),
        Optional.of("2026-12-15"),
        Optional.empty(),
        Optional.empty());
  }

  private String[] ott(String para) {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(smtp, atLeastOnce()).send(cap.capture());
    MailMessage ultimo = null;
    for (MailMessage m : cap.getAllValues()) {
      if (m.to().value().equals(para)) {
        ultimo = m;
      }
    }
    Matcher mt = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=([a-z]+)").matcher(ultimo.text());
    assertThat(mt.find()).isTrue();
    return new String[] {mt.group(1), mt.group(2)};
  }

  @Test
  void convite_so_zera_needs_completion_pela_troca_de_senha_na_sessao_de_convite()
      throws Exception {
    Api a = new Api(mvc);
    String email = "inv-" + UUID.randomUUID() + "@example.fr";
    InviteResult r = invitations.invite(convite(email));
    criados.add(r.userId());
    assertThat(r.emailSent()).isTrue();

    // a conta existe, mas ninguém conhece a senha
    assertThat(a.login(email, "Sup3rSecret!xyz").code()).isEqualTo("invalid_credentials");

    String[] t = ott(email);
    assertThat(t[1]).isEqualTo("invite");
    Api.Resp red = a.post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("kind").asString()).isEqualTo("invite");
    assertThat(red.body().path("needs_completion").asBoolean()).isTrue();
    assertThat(red.body().path("user").path("user_metadata").path("invited_by_name").asString())
        .isEqualTo("Mme Dupont");
    String at = red.body().path("access_token").asString();

    // T13: PUT /user não zera needs_completion
    Api.Resp put =
        a.put(
            "/auth/v1/user",
            Map.of("data", Map.of("needs_completion", false, "full_name", "Léa M.")),
            at);
    assertThat(put.status()).isEqualTo(200);
    assertThat(put.body().path("user_metadata").path("needs_completion").asBoolean()).isTrue();
    assertThat(
            a.get("/auth/v1/user", at)
                .body()
                .path("user_metadata")
                .path("needs_completion")
                .asBoolean())
        .isTrue();

    // só /password/change na sessão de convite zera
    Api.Resp troca =
        a.post("/auth/v1/password/change", Map.of("new_password", "MinhaNovaSenha#1"), at);
    assertThat(troca.status()).isEqualTo(200);
    assertThat(troca.body().path("user_metadata").path("needs_completion").asBoolean(true))
        .isFalse();
    loginDelay.reset(); // o login com a senha desconhecida (acima) atrasou o par (IP, conta)
    assertThat(
            a.login(email, "MinhaNovaSenha#1")
                .body()
                .path("user")
                .path("user_metadata")
                .path("needs_completion")
                .asBoolean(true))
        .isFalse();
  }

  @Test
  void reenviar_invalida_o_link_anterior_e_conta_ativada_nao_aceita_reenvio() throws Exception {
    Api a = new Api(mvc);
    String email = "inv-" + UUID.randomUUID() + "@example.fr";
    InviteResult r = invitations.invite(convite(email));
    criados.add(r.userId());
    String[] primeiro = ott(email);

    invitations.resend(
        new ResendCommand(r.userId(), BAILLEUR, "Mme Dupont", Optional.empty(), Optional.empty()));
    String[] segundo = ott(email);
    assertThat(segundo[0]).isNotEqualTo(primeiro[0]);

    assertThat(a.post("/auth/v1/redeem", Map.of("token", primeiro[0])).code())
        .as("link antigo morreu")
        .isEqualTo("otp_expired");
    Api.Resp ok = a.post("/auth/v1/redeem", Map.of("token", segundo[0]));
    assertThat(ok.status()).isEqualTo(200);

    a.post(
        "/auth/v1/password/change",
        Map.of("new_password", "MinhaNovaSenha#1"),
        ok.body().path("access_token").asString());
    assertThatThrownBy(
            () ->
                invitations.resend(
                    new ResendCommand(
                        r.userId(), BAILLEUR, "X", Optional.empty(), Optional.empty())))
        .isInstanceOf(ApiException.class);
  }

  @Test
  void recovery_numa_conta_pendente_nao_zera_needs_completion_e_convite_duplicado_e_recusado()
      throws Exception {
    Api a = new Api(mvc);
    String email = "inv-" + UUID.randomUUID() + "@example.fr";
    InviteResult r = invitations.invite(convite(email));
    criados.add(r.userId());
    assertThatThrownBy(() -> invitations.invite(convite(email))).isInstanceOf(ApiException.class);

    a.post("/auth/v1/recover", Map.of("email", email));
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(bg, atLeastOnce()).send(cap.capture());
    Matcher mt = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=recovery").matcher(cap.getValue().text());
    assertThat(mt.find()).isTrue();
    Api.Resp red = a.post("/auth/v1/redeem", Map.of("token", mt.group(1), "kind", "recovery"));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("needs_completion").asBoolean()).isTrue();
    Api.Resp troca =
        a.post(
            "/auth/v1/password/change",
            Map.of("new_password", "MinhaNovaSenha#1"),
            red.body().path("access_token").asString());
    assertThat(troca.status()).isEqualTo(200);
    assertThat(troca.body().path("user_metadata").path("needs_completion").asBoolean())
        .as("só convite zera")
        .isTrue();
  }
}
