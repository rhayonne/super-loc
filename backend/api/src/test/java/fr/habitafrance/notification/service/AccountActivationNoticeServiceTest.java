package fr.habitafrance.notification.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.repository.PlatformSettingsRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Pessoas;
import java.util.Optional;
import org.junit.jupiter.api.Test;

/** notify-activation: só a administração da plataforma, e o e-mail vem inteiro do servidor. */
class AccountActivationNoticeServiceTest {
  private final ProfilRepository profils = mock(ProfilRepository.class);
  private final PlatformSettingsRepository platform = mock(PlatformSettingsRepository.class);

  private DefaultAccountActivationNoticeService service(NoticeSupport s) {
    return new DefaultAccountActivationNoticeService(
        s.callers,
        profils,
        platform,
        s.mail,
        new ActivationMailComposer(),
        s.throttle,
        s.app,
        s.limits);
  }

  @Test
  void super_admin_avisa_o_proprietaire_ativado_com_suporte_e_manual() {
    NoticeSupport s = new NoticeSupport(Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null));
    UserId alvo = Pessoas.novoId();
    var perfil = Pessoas.profil(alvo, TypeCompte.PROPRIETAIRE, true, null);
    when(profils.find(alvo)).thenReturn(Optional.of(perfil));
    when(platform.supportEmail()).thenReturn(Optional.of("aide@habitafrance.fr"));

    NotifyResult r = service(s).notifyActivated(s.who, alvo);

    assertThat(r.sent()).isTrue();
    MailMessage m = s.sent().getFirst();
    assertThat(m.to().value()).isEqualTo(perfil.email());
    assertThat(m.html()).contains("https://app.habitafrance.fr/manual/index.html");
    assertThat(m.html()).contains("aide@habitafrance.fr");
  }

  @Test
  void admin_systeme_tambem_pode_mas_proprietaire_admin_groupe_e_locataire_nao() {
    for (TypeCompte t :
        new TypeCompte[] {TypeCompte.PROPRIETAIRE, TypeCompte.ADMIN_GROUPE, TypeCompte.LOCATAIRE}) {
      NoticeSupport s = new NoticeSupport(Pessoas.appelant(t, true, 1L));
      assertThatThrownBy(() -> service(s).notifyActivated(s.who, Pessoas.novoId()))
          .isInstanceOfSatisfying(
              ApiException.class,
              e -> {
                assertThat(e.status()).isEqualTo(403);
                assertThat(e.getMessage()).isEqualTo("Réservé aux administrateurs.");
              });
      assertThat(s.sent()).isEmpty();
    }
    NoticeSupport ok = new NoticeSupport(Pessoas.appelant(TypeCompte.ADMIN_SYSTEME, true, null));
    UserId alvo = Pessoas.novoId();
    when(profils.find(alvo))
        .thenReturn(Optional.of(Pessoas.profil(alvo, TypeCompte.PROPRIETAIRE, true, null)));
    when(platform.supportEmail()).thenReturn(Optional.empty());
    assertThat(service(ok).notifyActivated(ok.who, alvo).sent()).isTrue();
  }

  @Test
  void admin_desativado_e_recusado() {
    NoticeSupport s = new NoticeSupport(Pessoas.appelant(TypeCompte.SUPER_ADMIN, false, null));
    assertThatThrownBy(() -> service(s).notifyActivated(s.who, Pessoas.novoId()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
  }

  @Test
  void conta_inexistente_404_e_conta_nao_ativa_400_sem_enviar() {
    NoticeSupport s = new NoticeSupport(Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null));
    UserId fantasma = Pessoas.novoId();
    when(profils.find(fantasma)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service(s).notifyActivated(s.who, fantasma))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
    UserId inativo = Pessoas.novoId();
    when(profils.find(inativo))
        .thenReturn(Optional.of(Pessoas.profil(inativo, TypeCompte.PROPRIETAIRE, false, null)));
    assertThatThrownBy(() -> service(s).notifyActivated(s.who, inativo))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(400);
              assertThat(e.getMessage()).isEqualTo("Ce compte n'est pas activé.");
            });
    assertThat(s.sent()).isEmpty();
  }

  @Test
  void nome_com_html_e_suporte_malicioso_sao_escapados_e_smtp_falho_nao_vaza_detalhe() {
    NoticeSupport s = new NoticeSupport(Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null));
    UserId alvo = Pessoas.novoId();
    var perfil =
        new fr.habitafrance.compte.model.Profil(
            alvo,
            "p@example.fr",
            "<img src=x onerror=alert(1)>",
            "",
            true,
            java.util.OptionalLong.empty(),
            TypeCompte.PROPRIETAIRE,
            Optional.empty(),
            Optional.empty());
    when(profils.find(alvo)).thenReturn(Optional.of(perfil));
    when(platform.supportEmail()).thenReturn(Optional.of("x\"><script>@evil.fr"));
    when(s.mail.send(org.mockito.ArgumentMatchers.any())).thenReturn(false);
    NotifyResult r = service(s).notifyActivated(s.who, alvo);
    assertThat(r.sent()).isFalse();
    assertThat(r.smtpError()).isPresent();
    MailMessage m = s.sent().getFirst();
    assertThat(m.html()).doesNotContain("<img src=x", "<script>");
  }
}
