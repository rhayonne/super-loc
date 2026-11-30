package fr.habitafrance.notification.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.notification.model.RecetteContext;
import fr.habitafrance.notification.repository.RecetteMailRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Pessoas;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import org.junit.jupiter.api.Test;

class QuittanceNoticeServiceTest {
  private final RecetteMailRepository recettes = mock(RecetteMailRepository.class);
  private final ProfilRepository profils = mock(ProfilRepository.class);
  private final Appelant bailleur = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, null);
  private final UserId locId = Pessoas.novoId();

  private DefaultQuittanceNoticeService service(NoticeSupport s) {
    return new DefaultQuittanceNoticeService(
        s.callers,
        recettes,
        profils,
        s.activation,
        s.mail,
        new QuittanceMailComposer(),
        s.dev,
        s.throttle,
        s.app,
        s.limits);
  }

  private RecetteContext recette(
      UserId owner,
      String sens,
      String notes,
      String statut,
      String montant,
      String recu,
      List<UserId> tenants) {
    return new RecetteContext(
        owner,
        Optional.empty(),
        OptionalLong.empty(),
        sens,
        notes,
        statut,
        new BigDecimal(montant),
        recu == null ? Optional.empty() : Optional.of(new BigDecimal(recu)),
        LocalDate.parse("2026-12-05"),
        "Résidence <b>Soleil</b>",
        "Chambre 3",
        "Mme Dupont",
        tenants);
  }

  private void liberado(RecetteContext c) {
    when(recettes.isVisibleTo(bailleur.id(), 5)).thenReturn(true);
    when(recettes.context(5)).thenReturn(Optional.of(c));
  }

  private void locatario() {
    when(profils.findAll(List.of(locId)))
        .thenReturn(List.of(Pessoas.profil(locId, TypeCompte.LOCATAIRE, true, null)));
  }

  @Test
  void quitance_de_aluguel_pago_envia_sem_montante_nem_iban_e_reserva_o_anti_spam() {
    NoticeSupport s = new NoticeSupport(bailleur);
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450.00", "450.00", List.of(locId)));
    locatario();
    when(recettes.claim(5, "quittance")).thenReturn(true);

    NotifyResult r = service(s).send(s.who, 5, Optional.empty());

    assertThat(r.sent()).isTrue();
    MailMessage m = s.sent().getFirst();
    assertThat(m.subject()).startsWith("Votre quittance de décembre 2026 est disponible");
    assertThat(m.html()).doesNotContain("450", "IBAN", "<b>Soleil</b>");
    assertThat(m.text()).doesNotContain("450");
    verify(recettes, never()).release(anyLong(), anyString());
  }

  @Test
  void deposito_pagamento_parcial_e_tipos_sem_direito() {
    // depósito recebido → recibo de depósito
    NoticeSupport s = new NoticeSupport(bailleur);
    liberado(
        recette(
            bailleur.id(),
            "recevoir",
            "Dépôt de garantie (caution)",
            "a_recevoir",
            "450",
            "100",
            List.of(locId)));
    locatario();
    when(recettes.claim(5, "depot")).thenReturn(true);
    assertThat(service(s).send(s.who, 5, Optional.empty()).sent()).isTrue();
    assertThat(s.sent().getFirst().subject()).contains("reçu de dépôt de garantie");

    // parcial → recibo de pagamento
    NoticeSupport p = new NoticeSupport(bailleur);
    liberado(recette(bailleur.id(), "recevoir", "", "a_recevoir", "450", "100", List.of(locId)));
    when(recettes.claim(5, "recu")).thenReturn(true);
    assertThat(service(p).send(p.who, 5, Optional.empty()).sent()).isTrue();
    assertThat(p.sent().getFirst().subject()).contains("reçu de paiement");

    org.mockito.Mockito.clearInvocations(recettes);
    // sem direito: nada recebido, reembolso (sens=payer), notas livres
    for (RecetteContext c :
        List.of(
            recette(bailleur.id(), "recevoir", "", "a_recevoir", "450", null, List.of(locId)),
            recette(bailleur.id(), "payer", "", "recu", "450", "450", List.of(locId)),
            recette(
                bailleur.id(),
                "recevoir",
                "Remboursement",
                "recu",
                "450",
                "450",
                List.of(locId)))) {
      NoticeSupport q = new NoticeSupport(bailleur);
      liberado(c);
      assertThatThrownBy(() -> service(q).send(q.who, 5, Optional.empty()))
          .isInstanceOfSatisfying(
              ApiException.class,
              e -> {
                assertThat(e.status()).isEqualTo(400);
                assertThat(e.getMessage())
                    .isEqualTo("Cette ligne ne donne pas droit à un document.");
              });
      verify(recettes, never()).claim(anyLong(), anyString());
    }
  }

  @Test
  void so_o_dono_da_linha_ou_super_admin_ativo() {
    // outro proprietário vê a linha (RLS) mas não é o dono: 403
    Appelant outro = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, null);
    NoticeSupport s = new NoticeSupport(outro);
    when(recettes.isVisibleTo(outro.id(), 5)).thenReturn(true);
    when(recettes.context(5))
        .thenReturn(
            Optional.of(
                recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId))));
    assertThatThrownBy(() -> service(s).send(s.who, 5, Optional.empty()))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo("Action réservée au bailleur.");
            });
    verify(recettes, never()).claim(anyLong(), anyString());

    // locataire (que a RLS deixa ler a própria linha) também não
    Appelant loc = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    NoticeSupport l = new NoticeSupport(loc);
    when(recettes.isVisibleTo(loc.id(), 5)).thenReturn(true);
    when(recettes.context(5))
        .thenReturn(
            Optional.of(
                recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(loc.id()))));
    assertThatThrownBy(() -> service(l).send(l.who, 5, Optional.empty()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));

    // super admin ativo pode; desativado não
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    NoticeSupport a = new NoticeSupport(sa);
    when(recettes.isVisibleTo(sa.id(), 5)).thenReturn(true);
    when(recettes.context(5))
        .thenReturn(
            Optional.of(
                recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId))));
    locatario();
    when(recettes.claim(5, "quittance")).thenReturn(true);
    assertThat(service(a).send(a.who, 5, Optional.empty()).sent()).isTrue();
    Appelant saInativo = Pessoas.appelant(TypeCompte.SUPER_ADMIN, false, null);
    NoticeSupport b = new NoticeSupport(saInativo);
    when(recettes.isVisibleTo(saInativo.id(), 5)).thenReturn(true);
    assertThatThrownBy(() -> service(b).send(b.who, 5, Optional.empty()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
  }

  @Test
  void linha_invisivel_403_e_linha_inexistente_404() {
    NoticeSupport s = new NoticeSupport(bailleur);
    when(recettes.isVisibleTo(bailleur.id(), 5)).thenReturn(false);
    assertThatThrownBy(() -> service(s).send(s.who, 5, Optional.empty()))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo("Accès refusé à cette ligne.");
            });
    when(recettes.isVisibleTo(bailleur.id(), 6)).thenReturn(true);
    when(recettes.context(6)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> service(s).send(s.who, 6, Optional.empty()))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }

  @Test
  void anti_spam_24h_segunda_chamada_e_ignorada_e_smtp_falho_libera_a_reserva() {
    NoticeSupport s = new NoticeSupport(bailleur);
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId)));
    locatario();
    when(recettes.claim(5, "quittance")).thenReturn(false);
    NotifyResult r = service(s).send(s.who, 5, Optional.empty());
    assertThat(r.sent()).isFalse();
    assertThat(r.skipped()).contains("déjà envoyé (24 h)");
    assertThat(s.sent()).isEmpty();

    NoticeSupport f = new NoticeSupport(bailleur);
    when(f.mail.send(org.mockito.ArgumentMatchers.any())).thenReturn(false);
    when(recettes.claim(5, "quittance")).thenReturn(true);
    assertThat(service(f).send(f.who, 5, Optional.empty()).sent()).isFalse();
    verify(recettes).release(5, "quittance");
  }

  @Test
  void sem_destinatario_nada_e_reservado_conta_nao_ativada_sem_link_e_dev_override() {
    NoticeSupport s = new NoticeSupport(bailleur);
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of()));
    NotifyResult r = service(s).send(s.who, 5, Optional.empty());
    assertThat(r.smtpError()).contains("aucun destinataire à notifier.");
    verify(recettes, never()).claim(anyLong(), anyString());

    NoticeSupport p = new NoticeSupport(bailleur);
    p.pending(locId);
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId)));
    locatario();
    when(recettes.claim(5, "quittance")).thenReturn(true);
    service(p).send(p.who, 5, Optional.empty());
    assertThat(p.sent().getFirst().html()).doesNotContain("href=");
    assertThat(p.sent().getFirst().text()).contains("Activez d'abord");

    NoticeSupport d = new NoticeSupport(bailleur);
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId)));
    when(recettes.claim(5, "quittance")).thenReturn(true);
    service(d).send(d.who, 5, Optional.of("atacante@evil.fr"));
    assertThat(d.sent().getFirst().to().value()).isEqualTo(locatario_email());
  }

  private String locatario_email() {
    return locId + "@example.fr";
  }

  @Test
  void dois_destinatarios_com_o_mesmo_endereco_recebem_uma_so_mensagem() {
    NoticeSupport s = new NoticeSupport(bailleur);
    UserId outro = Pessoas.novoId();
    liberado(recette(bailleur.id(), "recevoir", "", "recu", "450", "450", List.of(locId, outro)));
    var a =
        new fr.habitafrance.compte.model.Profil(
            locId,
            "mesmo@example.fr",
            "A",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    var b =
        new fr.habitafrance.compte.model.Profil(
            outro,
            "MESMO@example.fr",
            "B",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    when(profils.findAll(List.of(locId, outro))).thenReturn(List.of(a, b));
    when(recettes.claim(5, "quittance")).thenReturn(true);
    service(s).send(s.who, 5, Optional.empty());
    assertThat(s.sent()).hasSize(1);
  }
}
