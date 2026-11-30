package fr.habitafrance.notification.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.notification.config.NotificationProperties;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.repository.PlatformSettingsRepository;
import fr.habitafrance.shared.config.RateLimitProperties;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.InMemoryRateLimiter;
import fr.habitafrance.shared.ratelimit.Throttle;
import fr.habitafrance.support.Pessoas;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.Mockito;

/**
 * notify-proprietaire é PÚBLICA: o conteúdo vem da conta (relida do banco), só vale para conta
 * proprietaire recém-criada e ainda inativa, e tem limites por IP e por e-mail.
 */
class NewOwnerNoticeServiceTest {
  private static final Instant AGORA = Instant.parse("2026-11-29T12:00:00Z");
  private final ProfilRepository profils = mock(ProfilRepository.class);
  private final PlatformSettingsRepository platform = mock(PlatformSettingsRepository.class);
  private final MailSender mail = mock(MailSender.class);
  private final Clock relogio = Clock.fixed(AGORA, ZoneOffset.UTC);

  private DefaultNewOwnerNoticeService service(String destinoConfigurado, int porHora) {
    when(mail.send(org.mockito.ArgumentMatchers.any())).thenReturn(true);
    return new DefaultNewOwnerNoticeService(
        profils,
        platform,
        mail,
        new NewOwnerMailComposer(),
        new Throttle(new InMemoryRateLimiter(relogio, 1000)),
        new NotificationProperties(destinoConfigurado, 15),
        new RateLimitProperties(30, 150, 30, 1000, 30, porHora),
        relogio);
  }

  private Profil conta(boolean ativo, TypeCompte tipo, Instant criadoEm, String nome) {
    return new Profil(
        Pessoas.novoId(),
        "novo@example.fr",
        nome,
        "+33612345678",
        ativo,
        OptionalLong.empty(),
        tipo,
        Optional.empty(),
        Optional.of(criadoEm));
  }

  private MailMessage unico() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    Mockito.verify(mail).send(cap.capture());
    return cap.getValue();
  }

  @Test
  void conta_recente_proprietaire_inativa_notifica_o_destino_configurado_na_base_primeiro() {
    when(profils.findByEmail("novo@example.fr"))
        .thenReturn(
            Optional.of(
                conta(
                    false,
                    TypeCompte.PROPRIETAIRE,
                    AGORA.minus(2, ChronoUnit.MINUTES),
                    "Marie Durand")));
    when(platform.newAccountsEmail()).thenReturn(Optional.of("admin-base@example.fr"));
    NotifyResult r =
        service("admin-env@example.fr", 10)
            .notify("  NOVO@example.fr ", "Bonjour admin", "203.0.113.1");
    assertThat(r.sent()).isTrue();
    MailMessage m = unico();
    assertThat(m.to().value()).isEqualTo("admin-base@example.fr");
    assertThat(m.subject()).isEqualTo("[Nouveau compte propriétaire] Marie Durand");
    assertThat(m.html()).contains("Marie Durand", "+33612345678", "Bonjour admin");
  }

  @Test
  void destino_cai_para_a_variavel_e_depois_para_o_super_admin() {
    when(profils.findByEmail("novo@example.fr"))
        .thenReturn(Optional.of(conta(false, TypeCompte.PROPRIETAIRE, AGORA, "M")));
    when(platform.newAccountsEmail()).thenReturn(Optional.empty());
    service("admin-env@example.fr", 10).notify("novo@example.fr", null, "203.0.113.1");
    assertThat(unico().to().value()).isEqualTo("admin-env@example.fr");

    Mockito.reset(mail);
    when(platform.superAdminEmail()).thenReturn(Optional.of("sa@example.fr"));
    service("", 10).notify("novo@example.fr", null, "203.0.113.1");
    assertThat(unico().to().value()).isEqualTo("sa@example.fr");
  }

  @Test
  void sem_nenhum_destino_responde_no_recipient() {
    when(profils.findByEmail("novo@example.fr"))
        .thenReturn(Optional.of(conta(false, TypeCompte.PROPRIETAIRE, AGORA, "M")));
    when(platform.newAccountsEmail()).thenReturn(Optional.empty());
    when(platform.superAdminEmail()).thenReturn(Optional.empty());
    NotifyResult r = service(null, 10).notify("novo@example.fr", null, "203.0.113.1");
    assertThat(r.sent()).isFalse();
    assertThat(r.reason()).contains("no_recipient");
  }

  @Test
  void mesma_resposta_para_tudo_que_nao_e_inscricao_recente_de_proprietaire_inativo() {
    Instant velha = AGORA.minus(16, ChronoUnit.MINUTES);
    var casos =
        List.of(
            Optional.<Profil>empty(),
            Optional.of(conta(false, TypeCompte.PROPRIETAIRE, velha, "Velho")),
            Optional.of(conta(true, TypeCompte.PROPRIETAIRE, AGORA, "Ativo")),
            Optional.of(conta(false, TypeCompte.LOCATAIRE, AGORA, "Loc")),
            Optional.of(conta(false, TypeCompte.SUPER_ADMIN, AGORA, "Sa")));
    for (Optional<Profil> c : casos) {
      Mockito.reset(profils, mail);
      when(profils.findByEmail("x@example.fr")).thenReturn(c);
      NotifyResult r =
          service("admin@example.fr", 10).notify("x@example.fr", "nota", "203.0.113.1");
      assertThat(r.sent()).isFalse();
      assertThat(r.reason()).contains("no_recent_signup");
      Mockito.verify(mail, Mockito.never()).send(org.mockito.ArgumentMatchers.any());
    }
  }

  @Test
  void e_mail_ausente_ou_vazio_e_missing_email_sem_consultar_o_banco() {
    NotifyResult r = service("a@example.fr", 10).notify("  ", "x", "203.0.113.1");
    assertThat(r.reason()).contains("missing_email");
    assertThat(service("a@example.fr", 10).notify(null, "x", "203.0.113.1").reason())
        .contains("missing_email");
    Mockito.verifyNoInteractions(profils);
  }

  @Test
  void html_no_nome_e_na_nota_e_escapado_e_a_nota_e_limitada_a_2000() {
    when(profils.findByEmail("novo@example.fr"))
        .thenReturn(
            Optional.of(conta(false, TypeCompte.PROPRIETAIRE, AGORA, "<script>alert(1)</script>")));
    when(platform.newAccountsEmail()).thenReturn(Optional.of("admin@example.fr"));
    service("", 10).notify("novo@example.fr", "<b>x</b>" + "y".repeat(5000), "203.0.113.1");
    MailMessage m = unico();
    assertThat(m.html()).doesNotContain("<script>alert", "<b>x</b>");
    assertThat(m.html().length()).isLessThan(6000);
    assertThat(m.subject()).doesNotContain("<");
  }

  @Test
  void limite_por_ip_e_por_e_mail_anti_spam_na_rota_publica() {
    when(profils.findByEmail("novo@example.fr")).thenReturn(Optional.empty());
    DefaultNewOwnerNoticeService s = service("", 3);
    for (int i = 0; i < 3; i++) {
      s.notify("a" + i + "@example.fr", null, "203.0.113.1");
    }
    assertThatThrownBy(() -> s.notify("zzz@example.fr", null, "203.0.113.1"))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
    // outro IP não é afetado
    assertThat(s.notify("outro@example.fr", null, "203.0.113.2").sent()).isFalse();
    // o mesmo e-mail só pode disparar 3 vezes em 15 min, mesmo vindo de IPs diferentes
    for (int i = 0; i < 3; i++) {
      s.notify("alvo@example.fr", null, "198.51.100." + i);
    }
    assertThatThrownBy(() -> s.notify("alvo@example.fr", null, "198.51.100.9"))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }
}
