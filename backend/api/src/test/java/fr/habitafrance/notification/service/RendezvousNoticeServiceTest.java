package fr.habitafrance.notification.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.model.VisiteContext;
import fr.habitafrance.notification.repository.VisiteRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Pessoas;
import java.time.Instant;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class RendezvousNoticeServiceTest {
  private final VisiteRepository visites = mock(VisiteRepository.class);
  private final Appelant bailleur = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, null);

  private DefaultRendezvousNoticeService service(NoticeSupport s) {
    return new DefaultRendezvousNoticeService(
        s.callers, visites, s.mail, new RendezvousMailComposer(), s.dev, s.throttle, s.limits);
  }

  private VisiteContext visite(String inviteEmail, String locataireEmail, String notes) {
    return new VisiteContext(
        "visite",
        "Visiteur",
        inviteEmail,
        "Léa <b>Invitée</b>",
        locataireEmail,
        "Mme Dupont",
        "Résidence Soleil",
        "1 rue X",
        Instant.parse("2026-12-10T10:00:00Z"),
        Instant.parse("2026-12-10T11:00:00Z"),
        notes);
  }

  @Test
  void convite_do_proprietario_vai_ao_e_mail_do_convidado_e_marca_notificado() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7))
        .thenReturn(Optional.of(visite("lea@example.fr", "loc@example.fr", "Apportez <i>RIB</i>")));

    NotifyResult r = service(s).notifyRendezvous(s.who, 7, Optional.empty());

    assertThat(r.sent()).isTrue();
    assertThat(r.recipient()).contains("lea@example.fr");
    MailMessage m = s.sent().getFirst();
    assertThat(m.to().value()).isEqualTo("lea@example.fr");
    assertThat(m.subject()).startsWith("Rendez-vous — Visite le 10/12/2026");
    assertThat(m.html()).contains("11:00").contains("Résidence Soleil — 1 rue X");
    assertThat(m.html()).doesNotContain("<b>Invitée</b>", "<i>RIB</i>");
    verify(visites).markNotified(7);
  }

  @Test
  void sem_convidado_usa_o_e_mail_do_locataire_ligado() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.of(visite("  ", "loc@example.fr", null)));
    assertThat(service(s).notifyRendezvous(s.who, 7, Optional.empty()).recipient())
        .contains("loc@example.fr");
  }

  @Test
  void sem_nenhum_destinatario_nao_envia() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.of(visite(null, null, null)));
    NotifyResult r = service(s).notifyRendezvous(s.who, 7, Optional.empty());
    assertThat(r.sent()).isFalse();
    assertThat(r.smtpError()).contains("aucun destinataire.");
    verify(visites, never()).markNotified(anyLong());
    assertThat(s.sent()).isEmpty();
  }

  @Test
  void rendezvous_alheio_403_pela_rls_e_nada_e_lido_nem_enviado() {
    NoticeSupport s = new NoticeSupport(Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, null));
    when(visites.isVisibleTo(s.callers.resolve(s.who).id(), 7)).thenReturn(false);
    assertThatThrownBy(() -> service(s).notifyRendezvous(s.who, 7, Optional.empty()))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo("Accès refusé à ce rendez-vous.");
            });
    verify(visites, never()).context(anyLong());
    assertThat(s.sent()).isEmpty();
  }

  @Test
  void rendezvous_que_sumiu_404() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service(s).notifyRendezvous(s.who, 7, Optional.empty()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }

  @Test
  void mailTo_so_vale_se_igual_ao_dev_test_email() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.of(visite("lea@example.fr", null, null)));
    assertThat(service(s).notifyRendezvous(s.who, 7, Optional.of("atacante@evil.fr")).recipient())
        .contains("lea@example.fr");
    assertThat(service(s).notifyRendezvous(s.who, 7, Optional.of(NoticeSupport.DEV)).recipient())
        .contains(NoticeSupport.DEV);
  }

  @Test
  void falha_do_smtp_nao_marca_notificado_e_nao_vaza_detalhe() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(s.mail.send(org.mockito.ArgumentMatchers.any())).thenReturn(false);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.of(visite("lea@example.fr", null, null)));
    NotifyResult r = service(s).notifyRendezvous(s.who, 7, Optional.empty());
    assertThat(r.sent()).isFalse();
    assertThat(r.smtpError()).isPresent();
    verify(visites, never()).markNotified(anyLong());
  }

  @Test
  void limite_por_usuario_contra_spam() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(visites.isVisibleTo(bailleur.id(), 7)).thenReturn(true);
    when(visites.context(7)).thenReturn(Optional.of(visite("lea@example.fr", null, null)));
    DefaultRendezvousNoticeService srv = service(s);
    for (int i = 0; i < 30; i++) {
      srv.notifyRendezvous(s.who, 7, Optional.empty());
    }
    assertThatThrownBy(() -> srv.notifyRendezvous(s.who, 7, Optional.empty()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }
}
