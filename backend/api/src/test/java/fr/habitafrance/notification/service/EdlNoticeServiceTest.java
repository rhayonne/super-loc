package fr.habitafrance.notification.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.edl.model.EdlContext;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.notification.model.EdlEvent;
import fr.habitafrance.notification.model.EdlNotice;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Pessoas;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import org.junit.jupiter.api.Test;

/** notify-edl: destinatários DERIVADOS do EDL e do papel do chamador (nunca do corpo). */
class EdlNoticeServiceTest {
  private final EdlAccess edls = mock(EdlAccess.class);
  private final ProfilRepository profils = mock(ProfilRepository.class);
  private final UserId bailleurId = Pessoas.novoId();
  private final UserId loc1 = Pessoas.novoId();
  private final UserId loc2 = Pessoas.novoId();

  private DefaultEdlNoticeService service(NoticeSupport s) {
    return new DefaultEdlNoticeService(
        s.callers,
        edls,
        profils,
        s.activation,
        s.mail,
        new EdlMailComposer(),
        s.dev,
        s.throttle,
        s.app,
        s.limits);
  }

  private EdlContext edl(
      boolean bailP,
      boolean bailL,
      String partie,
      List<UserId> tenants,
      String immeuble,
      String ownerName) {
    return new EdlContext(
        42,
        "entree",
        partie,
        "individuel",
        bailleurId,
        tenants.stream().findFirst(),
        OptionalLong.empty(),
        "2026-12-01",
        "2026-12-05",
        "450",
        null,
        null,
        null,
        null,
        bailP,
        bailL,
        "bailleur@example.fr",
        ownerName,
        immeuble,
        "Chambre 3",
        tenants,
        12);
  }

  private void perfis(UserId... ids) {
    for (UserId id : ids) {
      when(profils.findAll(List.of(id)))
          .thenReturn(List.of(Pessoas.profil(id, TypeCompte.LOCATAIRE, true, null)));
    }
    when(profils.findAll(List.of(ids)))
        .thenReturn(
            java.util.Arrays.stream(ids)
                .map(i -> Pessoas.profil(i, TypeCompte.LOCATAIRE, true, null))
                .toList());
  }

  private EdlNotice cmd(EdlEvent e) {
    return new EdlNotice(
        42, e, Optional.empty(), Optional.empty(), Optional.empty(), Optional.empty());
  }

  @Test
  void a_signer_so_o_bailleur_vai_para_o_locatario_e_locatario_nao_pode_pedir() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(
            edl(false, false, "privative", List.of(loc1), "Résidence Soleil", "Mme Dupont"));
    perfis(loc1);
    NotifyResult r = service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER));
    assertThat(r.sent()).isTrue();
    MailMessage m = s.sent().getFirst();
    assertThat(m.subject()).isEqualTo("État des lieux à signer — Résidence Soleil · Chambre 3");
    assertThat(m.html()).contains("Mme Dupont").contains("https://app.habitafrance.fr/");

    // o próprio locataire pedindo a_signer → 403
    Appelant loc =
        new Appelant(
            loc1,
            "l@example.fr",
            Optional.of(Pessoas.profil(loc1, TypeCompte.LOCATAIRE, true, null)));
    NoticeSupport t = new NoticeSupport(loc);
    when(edls.visibleContext(loc1, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
    assertThatThrownBy(() -> service(t).notifyEdl(t.who, cmd(EdlEvent.A_SIGNER)))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo("Action réservée au bailleur.");
            });
    assertThat(t.sent()).isEmpty();
  }

  @Test
  void um_envio_por_destinatario_sem_expor_os_enderecos_dos_colocatarios() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "commune", List.of(loc1, loc2), "R", "B"));
    perfis(loc1, loc2);
    service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER));
    List<MailMessage> enviados = s.sent();
    assertThat(enviados).hasSize(2);
    for (MailMessage m : enviados) {
      assertThat(m.text()).doesNotContain(loc1 + "@example.fr", loc2 + "@example.fr");
    }
    assertThat(enviados.stream().map(m -> m.to().value()).distinct()).hasSize(2);
  }

  @Test
  void conta_nao_ativada_recebe_o_aviso_sem_link_e_sem_gerar_link_de_ativacao() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(bailleur);
    s.pending(loc1);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "Mme Dupont"));
    perfis(loc1);
    service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER));
    MailMessage m = s.sent().getFirst();
    assertThat(m.html()).doesNotContain("href=").contains("Mme Dupont");
    assertThat(m.text()).contains("activez-le d'abord");
    assertThat(m.text()).doesNotContain("ott=");
  }

  @Test
  void bail_a_signer_so_se_o_chamador_ja_assinou_e_o_outro_ainda_nao() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    perfis(loc1);
    // chamador (bailleur) NÃO assinou
    NoticeSupport a = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
    NotifyResult r1 = service(a).notifyEdl(a.who, cmd(EdlEvent.BAIL_A_SIGNER));
    assertThat(r1.sent()).isFalse();
    assertThat(r1.skipped()).contains("appelant non signataire");
    // o outro já assinou
    NoticeSupport b = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(true, true, "privative", List.of(loc1), "R", "B"));
    assertThat(service(b).notifyEdl(b.who, cmd(EdlEvent.BAIL_A_SIGNER)).skipped())
        .contains("déjà signé");
    assertThat(b.sent()).isEmpty();
    // ok: bailleur assinou, locatário não
    NoticeSupport c = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(true, false, "privative", List.of(loc1), "R", "Mme Dupont"));
    assertThat(service(c).notifyEdl(c.who, cmd(EdlEvent.BAIL_A_SIGNER)).sent()).isTrue();
    assertThat(c.sent().getFirst().subject()).startsWith("Bail à signer");
  }

  @Test
  void bail_a_signer_do_locatario_vai_para_o_proprietario() {
    Appelant loc =
        new Appelant(
            loc1,
            "l@example.fr",
            Optional.of(Pessoas.profil(loc1, TypeCompte.LOCATAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(loc);
    when(edls.visibleContext(loc1, 42))
        .thenReturn(edl(false, true, "privative", List.of(loc1), "R", "Mme Dupont"));
    assertThat(service(s).notifyEdl(s.who, cmd(EdlEvent.BAIL_A_SIGNER)).sent()).isTrue();
    assertThat(s.sent().getFirst().to().value()).isEqualTo("bailleur@example.fr");
  }

  @Test
  void bail_signe_exige_as_duas_assinaturas_e_conta_as_echeances() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    perfis(loc1);
    NoticeSupport a = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(true, false, "privative", List.of(loc1), "R", "B"));
    assertThat(service(a).notifyEdl(a.who, cmd(EdlEvent.BAIL_SIGNE)).skipped())
        .contains("bail non signé des deux parties");
    NoticeSupport b = new NoticeSupport(bailleur);
    b.pending(loc1); // conta pendente: bail_signe NÃO leva o aviso de ativação
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(true, true, "privative", List.of(loc1), "R", "B"));
    assertThat(service(b).notifyEdl(b.who, cmd(EdlEvent.BAIL_SIGNE)).sent()).isTrue();
    MailMessage m = b.sent().getFirst();
    assertThat(m.html()).contains("Voir mes échéances");
    assertThat(m.text()).doesNotContain("activez-le d'abord");
  }

  @Test
  void accepte_e_addition_vao_ao_proprietario_com_nome_do_chamador_e_html_escapado() {
    Appelant loc =
        new Appelant(
            loc1,
            "l@example.fr",
            Optional.of(
                new Profil(
                    loc1,
                    "l@example.fr",
                    "Léa <i>Martin</i>",
                    "",
                    true,
                    OptionalLong.empty(),
                    TypeCompte.LOCATAIRE,
                    Optional.empty(),
                    Optional.empty())));
    NoticeSupport s = new NoticeSupport(loc);
    when(edls.visibleContext(loc1, 42))
        .thenReturn(
            edl(false, false, "privative", List.of(loc1), "Rés <b>x</b>", "Mme <u>Dupont</u>"));
    NotifyResult r =
        service(s)
            .notifyEdl(
                s.who,
                new EdlNotice(
                    42,
                    EdlEvent.ADDITION,
                    Optional.of("FAUX NOM"),
                    Optional.empty(),
                    Optional.of("Cuisine <script>x</script>"),
                    Optional.of("Tache <img src=x onerror=1>")));
    assertThat(r.sent()).isTrue();
    MailMessage m = s.sent().getFirst();
    assertThat(m.to().value()).isEqualTo("bailleur@example.fr");
    assertThat(m.html())
        .doesNotContain("<script>", "<img src=x", "<b>x</b>", "<u>Dupont</u>", "<i>Martin</i>");
    assertThat(m.html()).contains("&lt;script&gt;").doesNotContain("FAUX NOM");
    assertThat(m.subject()).startsWith("Nouvel avenant à un état des lieux — ");

    NoticeSupport t = new NoticeSupport(loc);
    when(edls.visibleContext(loc1, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
    service(t).notifyEdl(t.who, cmd(EdlEvent.ACCEPTE));
    assertThat(t.sent().getFirst().subject()).startsWith("État des lieux accepté");
  }

  /**
   * E4c / decisão 2: accepte e addition SÓ do locatário ou preneur DO EDL (ver o EDL não basta).
   */
  @Test
  void accepte_e_addition_so_de_locatario_ou_preneur_do_edl_quem_apenas_ve_recebe_403_sem_envio() {
    UserId outro = Pessoas.novoId();
    UserId membroEntreprise = Pessoas.novoId();
    for (EdlEvent evento : new EdlEvent[] {EdlEvent.ACCEPTE, EdlEvent.ADDITION}) {
      for (UserId quem : new UserId[] {bailleurId, outro, membroEntreprise}) {
        Appelant a =
            new Appelant(
                quem,
                "q@example.fr",
                Optional.of(Pessoas.profil(quem, TypeCompte.PROPRIETAIRE, true, null)));
        NoticeSupport s = new NoticeSupport(a);
        // a RLS MOSTRA o EDL a este chamador (proprietário, outro locatário com acesso de leitura,
        // admin)
        when(edls.visibleContext(quem, 42))
            .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
        assertThatThrownBy(() -> service(s).notifyEdl(s.who, cmd(evento)))
            .as("%s por %s", evento, quem)
            .isInstanceOfSatisfying(
                ApiException.class,
                e -> {
                  assertThat(e.status()).isEqualTo(403);
                  assertThat(e.code()).isEqualTo(ErrorCode.FORBIDDEN);
                  // mesmíssima mensagem de « a RLS não mostra o EDL »: nada distingue os dois casos
                  assertThat(e.getMessage()).isEqualTo(EdlAccess.DENIED_MESSAGE);
                });
        assertThat(s.sent()).as("nenhum e-mail para %s", evento).isEmpty();
      }
    }
  }

  @Test
  void accepte_e_addition_de_preneur_do_edl_commune_continuam_funcionando() {
    Appelant preneur =
        new Appelant(
            loc2,
            "p@example.fr",
            Optional.of(Pessoas.profil(loc2, TypeCompte.LOCATAIRE, true, null)));
    for (EdlEvent evento : new EdlEvent[] {EdlEvent.ACCEPTE, EdlEvent.ADDITION}) {
      NoticeSupport s = new NoticeSupport(preneur);
      when(edls.visibleContext(loc2, 42))
          .thenReturn(edl(false, false, "commune", List.of(loc1, loc2), "R", "B"));
      assertThat(service(s).notifyEdl(s.who, cmd(evento)).sent()).isTrue();
      assertThat(s.sent().getFirst().to().value()).isEqualTo("bailleur@example.fr");
    }
  }

  @Test
  void sem_nome_no_perfil_usa_o_nome_enviado_pelo_cliente_escapado() {
    Appelant semPerfil = new Appelant(loc1, "l@example.fr", Optional.empty());
    NoticeSupport s = new NoticeSupport(semPerfil);
    when(edls.visibleContext(loc1, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
    service(s)
        .notifyEdl(
            s.who,
            new EdlNotice(
                42,
                EdlEvent.ACCEPTE,
                Optional.of("Léa <b>M</b>"),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertThat(s.sent().getFirst().html()).contains("Léa &lt;b&gt;M&lt;/b&gt;");
  }

  @Test
  void edl_alheio_403_pela_rls_nada_e_enviado() {
    Appelant intruso = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    NoticeSupport s = new NoticeSupport(intruso);
    when(edls.visibleContext(intruso.id(), 42))
        .thenThrow(new ApiException(ErrorCode.FORBIDDEN, "Accès refusé à cet état des lieux."));
    for (EdlEvent e : EdlEvent.values()) {
      assertThatThrownBy(() -> service(s).notifyEdl(s.who, cmd(e)))
          .isInstanceOfSatisfying(ApiException.class, ex -> assertThat(ex.status()).isEqualTo(403));
    }
    assertThat(s.sent()).isEmpty();
  }

  @Test
  void mailTo_so_vale_se_igual_ao_dev_test_email_e_entrega_uma_unica_vez() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    perfis(loc1, loc2);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "commune", List.of(loc1, loc2), "R", "B"));
    NoticeSupport s = new NoticeSupport(bailleur);
    service(s)
        .notifyEdl(
            s.who,
            new EdlNotice(
                42,
                EdlEvent.A_SIGNER,
                Optional.empty(),
                Optional.of("atacante@evil.fr"),
                Optional.empty(),
                Optional.empty()));
    assertThat(s.sent()).hasSize(2);
    assertThat(s.sent().stream().map(m -> m.to().value())).doesNotContain("atacante@evil.fr");

    NoticeSupport d = new NoticeSupport(bailleur);
    service(d)
        .notifyEdl(
            d.who,
            new EdlNotice(
                42,
                EdlEvent.A_SIGNER,
                Optional.empty(),
                Optional.of(NoticeSupport.DEV),
                Optional.empty(),
                Optional.empty()));
    assertThat(d.sent()).hasSize(1);
    assertThat(d.sent().getFirst().to().value()).isEqualTo(NoticeSupport.DEV);
  }

  @Test
  void sem_destinatario_e_smtp_falho_e_limite_por_usuario() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "privative", List.of(), "R", "B"));
    assertThat(service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER)).smtpError())
        .contains("aucun destinataire à notifier.");

    NoticeSupport f = new NoticeSupport(bailleur);
    when(f.mail.send(org.mockito.ArgumentMatchers.any())).thenReturn(false);
    perfis(loc1);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "privative", List.of(loc1), "R", "B"));
    NotifyResult r = service(f).notifyEdl(f.who, cmd(EdlEvent.A_SIGNER));
    assertThat(r.sent()).isFalse();
    assertThat(r.smtpError()).isPresent();

    NoticeSupport l = new NoticeSupport(bailleur);
    DefaultEdlNoticeService srv = service(l);
    for (int i = 0; i < 30; i++) {
      srv.notifyEdl(l.who, cmd(EdlEvent.A_SIGNER));
    }
    assertThatThrownBy(() -> srv.notifyEdl(l.who, cmd(EdlEvent.A_SIGNER)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(429));
  }

  @Test
  void proprietario_sem_e_mail_e_404() {
    Appelant loc = new Appelant(loc1, "l@example.fr", Optional.empty());
    NoticeSupport s = new NoticeSupport(loc);
    EdlContext semEmail =
        new EdlContext(
            42,
            "entree",
            "privative",
            "individuel",
            bailleurId,
            Optional.of(loc1),
            OptionalLong.empty(),
            "2026-12-01",
            null,
            "450",
            null,
            null,
            null,
            null,
            false,
            false,
            "",
            "",
            "R",
            "",
            List.of(loc1),
            0);
    when(edls.visibleContext(loc1, 42)).thenReturn(semEmail);
    assertThatThrownBy(() -> service(s).notifyEdl(s.who, cmd(EdlEvent.ACCEPTE)))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }

  @Test
  void edl_de_saida_usa_data_de_saida() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    perfis(loc1);
    EdlContext saida =
        new EdlContext(
            42,
            "sortie",
            "privative",
            "individuel",
            bailleurId,
            Optional.of(loc1),
            OptionalLong.empty(),
            "2027-05-30",
            "2026-12-05",
            "450",
            null,
            null,
            null,
            null,
            false,
            false,
            "b@example.fr",
            "B",
            "R",
            "C",
            List.of(loc1),
            0);
    when(edls.visibleContext(bailleurId, 42)).thenReturn(saida);
    NoticeSupport s = new NoticeSupport(bailleur);
    service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER));
    assertThat(s.sent().getFirst().html())
        .contains("Date de sortie")
        .contains("30/05/2027")
        .contains("de sortie");
  }

  @Test
  void colocatarios_com_o_mesmo_endereco_geram_um_unico_envio() {
    Appelant bailleur =
        new Appelant(
            bailleurId,
            "b@example.fr",
            Optional.of(Pessoas.profil(bailleurId, TypeCompte.PROPRIETAIRE, true, null)));
    NoticeSupport s = new NoticeSupport(bailleur);
    when(edls.visibleContext(bailleurId, 42))
        .thenReturn(edl(false, false, "commune", List.of(loc1, loc2), "R", "B"));
    var a =
        new Profil(
            loc1,
            "mesmo@example.fr",
            "A",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    var b =
        new Profil(
            loc2,
            "mesmo@example.fr",
            "B",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    when(profils.findAll(List.of(loc1, loc2))).thenReturn(List.of(a, b));
    service(s).notifyEdl(s.who, cmd(EdlEvent.A_SIGNER));
    assertThat(s.sent()).hasSize(1);
  }
}
