package fr.habitafrance.functions;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.atLeast;
import static org.mockito.Mockito.verify;

import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;

/** notify-edl, notify-activation, notify-proprietaire, notify-rendezvous, send-quittance. */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class NotificationFunctionsIT extends FunctionsHttpSupport {

  private List<MailMessage> enviados() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(smtp, atLeast(0)).send(cap.capture());
    return cap.getAllValues();
  }

  // ---- notify-edl -----------------------------------------------------------------------------

  @Test
  void notify_edl_bailleur_pede_assinatura_ao_locatario_e_a_rls_bloqueia_o_intruso()
      throws Exception {
    World.Actor bailleur = world.actor("proprietaire", true, null, "Mme Dupont");
    World.Actor loc = world.actor("locataire", true, null, "Léa Martin");
    World.Actor intruso = world.actor("proprietaire", null);
    long imm = world.immeuble(bailleur.id(), "Résidence <b>Soleil</b>");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);

    Api.Resp ok = fn("notify-edl", Map.of("edlId", edl, "event", "a_signer"), bailleur.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("sent").asBoolean()).isTrue();
    MailMessage m = enviados().getFirst();
    assertThat(m.to().value()).isEqualTo(loc.email());
    assertThat(m.html()).contains("Léa".substring(0, 1)).doesNotContain("<b>Soleil</b>");

    Api.Resp negado = fn("notify-edl", Map.of("edlId", edl, "event", "a_signer"), intruso.token());
    assertThat(negado.status()).isEqualTo(403);
    assertThat(negado.body().path("error").asString())
        .isEqualTo("Accès refusé à cet état des lieux.");

    Api.Resp locPede = fn("notify-edl", Map.of("edlId", edl, "event", "a_signer"), loc.token());
    assertThat(locPede.status()).isEqualTo(403);
    assertThat(locPede.body().path("error").asString()).isEqualTo("Action réservée au bailleur.");
    assertThat(enviados()).hasSize(1);
  }

  @Test
  void notify_edl_parametros_invalidos_e_mailTo_fora_do_gate_ignorado() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    assertThat(fn("notify-edl", Map.of("event", "a_signer"), bailleur.token()).status())
        .isEqualTo(400);
    assertThat(fn("notify-edl", Map.of("edlId", edl, "event", "xx"), bailleur.token()).status())
        .isEqualTo(400);
    fn(
        "notify-edl",
        Map.of("edlId", edl, "event", "a_signer", "mailTo", "atacante@evil.fr"),
        bailleur.token());
    assertThat(enviados()).extracting(m -> m.to().value()).containsExactly(loc.email());
  }

  @Test
  void notify_edl_addition_do_locatario_vai_ao_proprietario_com_html_escapado() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", true, null, "Léa Martin");
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    Api.Resp r =
        fn(
            "notify-edl",
            Map.of(
                "edlId",
                edl,
                "event",
                "addition",
                "comodo",
                "Cuisine",
                "texte",
                "<script>alert(1)</script>"),
            loc.token());
    assertThat(r.status()).isEqualTo(200);
    MailMessage m = enviados().getFirst();
    assertThat(m.to().value()).isEqualTo(bailleur.email());
    assertThat(m.html()).doesNotContain("<script>").contains("&lt;script&gt;");
  }

  /**
   * E4c / decisão 2 (adverso): accepte/addition só do locatário ou preneur DO EDL. Quem apenas VÊ o
   * EDL (bailleur, super admin, membro da entreprise) recebe 403, e o corpo é BYTE-IDÊNTICO ao de
   * um locatário de OUTRO EDL e ao de um id inexistente: nada revela que o EDL existe.
   */
  @Test
  void notify_edl_accepte_e_addition_recusam_quem_so_ve_o_edl_sem_vazar_existencia()
      throws Exception {
    long entreprise = world.entreprise();
    World.Actor bailleur = world.actor("proprietaire", entreprise);
    World.Actor admin = world.actor("super_admin", null);
    World.Actor membro =
        world.actor("proprietaire", entreprise); // mesma entreprise (leitura via RLS)
    World.Actor loc = world.actor("locataire", true, null, "Léa Martin");
    World.Actor outroLoc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", entreprise);
    long outroImm = world.immeuble(world.actor("proprietaire", null).id(), "Outro");
    long edlAlheio =
        world.edl(
            world.actor("proprietaire", null).id(),
            outroLoc.id(),
            outroImm,
            null,
            "privative",
            null);

    for (String evento : new String[] {"accepte", "addition"}) {
      String esperado = null;
      for (World.Actor quem : new World.Actor[] {bailleur, admin, membro, outroLoc}) {
        Api.Resp r = fn("notify-edl", Map.of("edlId", edl, "event", evento), quem.token());
        assertThat(r.status()).as("%s por %s", evento, quem.fullName()).isEqualTo(403);
        assertThat(r.body().path("error").asString())
            .isEqualTo("Accès refusé à cet état des lieux.");
        assertThat(r.body().has("sent")).isFalse();
        String corpo = r.raw().replaceAll("\"instance\":\"[^\"]*\"", "");
        if (esperado == null) {
          esperado = corpo;
        }
        assertThat(corpo).as("corpo igual para todos os que não são parte").isEqualTo(esperado);
      }
      // outro locatário apontando para um id INEXISTENTE: mesmo corpo
      Api.Resp fantasma =
          fn("notify-edl", Map.of("edlId", 987654321L, "event", evento), outroLoc.token());
      assertThat(fantasma.status()).isEqualTo(403);
      assertThat(fantasma.raw().replaceAll("\"instance\":\"[^\"]*\"", "")).isEqualTo(esperado);
      // o locatário de OUTRO EDL não notifica o meu
      assertThat(
              fn("notify-edl", Map.of("edlId", edlAlheio, "event", evento), loc.token()).status())
          .isEqualTo(403);
    }
    assertThat(enviados()).as("nenhum e-mail saiu").isEmpty();

    // o locatário legítimo continua podendo
    assertThat(fn("notify-edl", Map.of("edlId", edl, "event", "accepte"), loc.token()).status())
        .isEqualTo(200);
    assertThat(enviados().getFirst().to().value()).isEqualTo(bailleur.email());
  }

  @Test
  void notify_edl_preneur_de_edl_commune_pode_aceitar_e_o_bailleur_nao() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor preneur = world.actor("locataire", true, null, "Preneur Un");
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), null, imm, null, "commune", null);
    world.preneur(edl, preneur.id());
    assertThat(
            fn("notify-edl", Map.of("edlId", edl, "event", "accepte"), bailleur.token()).status())
        .isEqualTo(403);
    assertThat(
            fn("notify-edl", Map.of("edlId", edl, "event", "addition"), preneur.token()).status())
        .isEqualTo(200);
  }

  @Test
  void notify_edl_limite_por_usuario_429() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    int ultimo = 0;
    for (int i = 0; i < 40 && ultimo != 429; i++) {
      ultimo =
          fn("notify-edl", Map.of("edlId", edl, "event", "a_signer"), bailleur.token()).status();
    }
    assertThat(ultimo).isEqualTo(429);
  }

  // ---- notify-activation ----------------------------------------------------------------------

  @Test
  void notify_activation_so_a_administracao_e_so_conta_ativa() throws Exception {
    World.Actor sa = world.actor("super_admin", null);
    World.Actor prop = world.actor("proprietaire", true, null, "Marie");
    World.Actor pendente = world.actor("proprietaire", false, null, "Pendente");
    Api.Resp ok = fn("notify-activation", Map.of("targetUserId", prop.id().toString()), sa.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("sent").asBoolean()).isTrue();
    assertThat(enviados().getFirst().to().value()).isEqualTo(prop.email());

    Api.Resp inativa =
        fn("notify-activation", Map.of("targetUserId", pendente.id().toString()), sa.token());
    assertThat(inativa.status()).isEqualTo(400);
    assertThat(inativa.body().path("error").asString()).isEqualTo("Ce compte n'est pas activé.");

    assertThat(
            fn("notify-activation", Map.of("targetUserId", prop.id().toString()), prop.token())
                .status())
        .isEqualTo(403);
    assertThat(fn("notify-activation", Map.of(), sa.token()).status()).isEqualTo(400);
    assertThat(
            fn(
                    "notify-activation",
                    Map.of("targetUserId", java.util.UUID.randomUUID().toString()),
                    sa.token())
                .status())
        .isEqualTo(404);
  }

  // ---- notify-proprietaire (pública) ----------------------------------------------------------

  @Test
  void notify_proprietaire_publica_so_para_inscricao_recente_de_proprietaire_inativo()
      throws Exception {
    world.setPlatformEmails("admin@example.fr", "aide@example.fr");
    World.Actor novo = world.actor("proprietaire", false, null, "Nouveau <b>Prop</b>");
    Api.Resp ok =
        api.post(
            "/functions/v1/notify-proprietaire",
            Map.of("email", novo.email(), "note", "Salut <i>admin</i>"));
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("sent").asBoolean()).isTrue();
    MailMessage m = enviados().getFirst();
    assertThat(m.to().value()).isEqualTo("admin@example.fr");
    assertThat(m.html()).doesNotContain("<b>Prop</b>", "<i>admin</i>");

    // nada do corpo é confiável: nome falso é ignorado; conta ativa/desconhecida = resposta neutra
    World.Actor ativo = world.actor("proprietaire", true, null, "Ativo");
    for (String email :
        new String[] {ativo.email(), "ninguem-" + java.util.UUID.randomUUID() + "@example.fr"}) {
      Api.Resp r =
          api.post("/functions/v1/notify-proprietaire", Map.of("email", email, "fullName", "Faux"));
      assertThat(r.status()).isEqualTo(200);
      assertThat(r.body().path("sent").asBoolean()).isFalse();
      assertThat(r.body().path("reason").asString()).isEqualTo("no_recent_signup");
    }
    assertThat(
            api.post("/functions/v1/notify-proprietaire", Map.of())
                .body()
                .path("reason")
                .asString())
        .isEqualTo("missing_email");
    assertThat(enviados()).hasSize(1);
  }

  // ---- notify-rendezvous ----------------------------------------------------------------------

  @Test
  void notify_rendezvous_so_o_dono_e_marca_notified_at() throws Exception {
    World.Actor dono = world.actor("proprietaire", null);
    World.Actor outro = world.actor("proprietaire", null);
    long visite =
        world.visite(
            dono.id(),
            null,
            "invite-" + java.util.UUID.randomUUID() + "@example.fr",
            "Notes <u>x</u>");
    Api.Resp ok = fn("notify-rendezvous", Map.of("visiteId", visite), dono.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("sent").asBoolean()).isTrue();
    assertThat(ok.body().path("recipient").asString()).startsWith("invite-");
    assertThat(
            world
                .admin()
                .sql("select notified_at is not null from public.\"Visites\" where id = :id")
                .param("id", visite)
                .query(Boolean.class)
                .single())
        .isTrue();
    assertThat(enviados().getFirst().html()).doesNotContain("<u>x</u>");

    Api.Resp negado = fn("notify-rendezvous", Map.of("visiteId", visite), outro.token());
    assertThat(negado.status()).isEqualTo(403);
    assertThat(negado.body().path("error").asString()).isEqualTo("Accès refusé à ce rendez-vous.");
    assertThat(fn("notify-rendezvous", Map.of(), dono.token()).status()).isEqualTo(400);
  }

  // ---- send-quittance -------------------------------------------------------------------------

  @Test
  void send_quittance_dono_ok_segunda_vez_pulada_e_outros_403() throws Exception {
    World.Actor dono = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    World.Actor outro = world.actor("proprietaire", null);
    long imm = world.immeuble(dono.id(), "Imm");
    long ch = world.chambre(imm, "Ch 1");
    long recette =
        world.recette(dono.id(), loc.id(), null, imm, ch, "recu", null, "450.00", "450.00");

    Api.Resp ok = fn("send-quittance", Map.of("recetteId", recette), dono.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("sent").asBoolean()).isTrue();
    MailMessage m = enviados().getFirst();
    assertThat(m.to().value()).isEqualTo(loc.email());
    assertThat(m.html() + m.text()).doesNotContain("450");

    Api.Resp de_novo = fn("send-quittance", Map.of("recetteId", recette), dono.token());
    assertThat(de_novo.body().path("sent").asBoolean()).isFalse();
    assertThat(de_novo.body().path("skipped").asString()).isEqualTo("déjà envoyé (24 h)");
    assertThat(enviados()).hasSize(1);

    assertThat(fn("send-quittance", Map.of("recetteId", recette), outro.token()).status())
        .isEqualTo(403);
    Api.Resp locPede = fn("send-quittance", Map.of("recetteId", recette), loc.token());
    assertThat(locPede.status()).isEqualTo(403);
    assertThat(locPede.body().path("error").asString()).isEqualTo("Action réservée au bailleur.");
    assertThat(fn("send-quittance", Map.of("recetteId", -1), dono.token()).status()).isEqualTo(400);
  }

  @Test
  void send_quittance_smtp_falho_devolve_a_reserva_e_linha_sem_direito_400() throws Exception {
    World.Actor dono = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(dono.id(), "Imm");
    long recette =
        world.recette(dono.id(), loc.id(), null, imm, null, "recu", null, "450.00", "450.00");
    long sem =
        world.recette(dono.id(), loc.id(), null, imm, null, "a_recevoir", null, "450.00", null);
    org.mockito.Mockito.when(smtp.send(any())).thenReturn(false);
    Api.Resp falha = fn("send-quittance", Map.of("recetteId", recette), dono.token());
    assertThat(falha.body().path("sent").asBoolean()).isFalse();
    assertThat(falha.body().path("smtpError").asString()).doesNotContain("Exception");
    org.mockito.Mockito.when(smtp.send(any())).thenReturn(true);
    assertThat(
            fn("send-quittance", Map.of("recetteId", recette), dono.token())
                .body()
                .path("sent")
                .asBoolean())
        .as("a reserva foi devolvida: pode tentar de novo")
        .isTrue();
    assertThat(fn("send-quittance", Map.of("recetteId", sem), dono.token()).status())
        .isEqualTo(400);
  }
}
