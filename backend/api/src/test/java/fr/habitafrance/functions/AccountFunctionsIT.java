package fr.habitafrance.functions;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;

/** delete-account, manage-user-auth, log-connection, record-signature-audit (HTTP + banco real). */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class AccountFunctionsIT extends FunctionsHttpSupport {

  // ---- contrato comum -------------------------------------------------------------------------

  @Test
  void sem_jwt_401_em_json_simples_com_a_chave_error_e_sem_dado_interno() throws Exception {
    for (String f :
        new String[] {
          "delete-account",
          "log-connection",
          "manage-user-auth",
          "record-signature-audit",
          "invite-locataire",
          "notify-edl",
          "notify-rendezvous",
          "notify-activation",
          "send-quittance"
        }) {
      Api.Resp r = fn(f, Map.of(), null);
      assertThat(r.status()).as(f).isEqualTo(401);
      assertThat(r.http().getContentType()).as(f).startsWith("application/json");
      assertThat(r.body().path("error").asString()).as(f).isNotBlank();
      assertThat(r.raw()).doesNotContain("Exception", "at fr.habitafrance");
    }
  }

  @Test
  void jwt_forjado_ou_de_sessao_revogada_e_401() throws Exception {
    World.Actor a = world.actor("locataire", null);
    assertThat(fn("log-connection", Map.of(), a.token() + "x").status()).isEqualTo(401);
    // logout revoga a sessão: o mesmo JWT passa a ser recusado NA HORA nas funções
    assertThat(api.post("/auth/v1/logout", null, a.token()).status()).isEqualTo(204);
    assertThat(fn("log-connection", Map.of(), a.token()).status()).isEqualTo(401);
  }

  // ---- delete-account -------------------------------------------------------------------------

  @Test
  void delete_account_sem_contrato_apaga_a_conta_e_o_jwt_morre() throws Exception {
    World.Actor a = world.actor("locataire", null);
    Api.Resp r = fn("delete-account", null, a.token());
    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body().path("success").asBoolean()).isTrue();
    assertThat(
            world
                .admin()
                .sql("select count(*) from public.\"Users_Client\" where id = :id")
                .param("id", a.id())
                .query(Long.class)
                .single())
        .isZero();
    assertThat(fn("delete-account", null, a.token()).status()).isEqualTo(401);
  }

  @Test
  void delete_account_com_contrato_400_com_a_mensagem_e_a_conta_continua() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
    Api.Resp r = fn("delete-account", null, loc.token());
    assertThat(r.status()).isEqualTo(400);
    assertThat(r.body().path("error").asString()).startsWith("Impossible de supprimer");
    assertThat(
            world
                .admin()
                .sql("select count(*) from public.\"Users_Client\" where id = :id")
                .param("id", loc.id())
                .query(Long.class)
                .single())
        .isEqualTo(1);
  }

  // ---- log-connection -------------------------------------------------------------------------

  @Test
  void log_connection_grava_nome_e_tipo_do_perfil_nao_do_corpo() throws Exception {
    World.Actor a = world.actor("proprietaire", true, null, "Marie Propriétaire");
    Api.Resp r =
        api.send(
            org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(
                    "/functions/v1/log-connection")
                .header(
                    "User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15) Firefox/121.0"),
            "{\"timezone\":\"Europe/Paris\",\"user_name\":\"FAUX\",\"user_type\":\"super_admin\"}",
            a.token(),
            "203.0.113.50");
    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body().path("ok").asBoolean()).isTrue();
    Map<String, Object> linha =
        world
            .admin()
            .sql(
                "select user_name, user_type, device, browser, timezone, ip_address, user_email from public.connection_logs where user_id = :id")
            .param("id", a.id())
            .query()
            .singleRow();
    assertThat(linha)
        .containsEntry("user_name", "Marie Propriétaire")
        .containsEntry("user_type", "proprietaire")
        .containsEntry("device", "Mac")
        .containsEntry("browser", "Firefox")
        .containsEntry("timezone", "Europe/Paris")
        .containsEntry("ip_address", "203.0.113.50")
        .containsEntry("user_email", a.email());
  }

  @Test
  void log_connection_sem_corpo_tambem_funciona() throws Exception {
    World.Actor a = world.actor("locataire", null);
    assertThat(fn("log-connection", null, a.token()).status()).isEqualTo(200);
  }

  // ---- manage-user-auth -----------------------------------------------------------------------

  @Test
  void manage_locataire_e_proprietaire_nao_administram_contas() throws Exception {
    World.Actor prop = world.actor("proprietaire", null);
    World.Actor alvo = world.actor("locataire", null);
    for (World.Actor quem : new World.Actor[] {prop, alvo}) {
      Api.Resp r =
          fn(
              "manage-user-auth",
              Map.of("targetUserId", alvo.id().toString(), "action", "ban"),
              quem.token());
      assertThat(r.status()).isEqualTo(403);
      assertThat(r.body().path("error").asString()).isEqualTo("Interdit");
    }
    assertThat(fn("log-connection", null, alvo.token()).status())
        .as("não foi banido")
        .isEqualTo(200);
  }

  @Test
  void manage_super_admin_ban_derruba_sessoes_unban_libera_e_set_password_revoga_tudo()
      throws Exception {
    World.Actor sa = world.actor("super_admin", null);
    World.Actor alvo = world.actor("locataire", null);
    String id = alvo.id().toString();

    assertThat(
            fn("manage-user-auth", Map.of("targetUserId", id, "action", "ban"), sa.token())
                .status())
        .isEqualTo(200);
    assertThat(fn("log-connection", null, alvo.token()).status())
        .as("banido: o JWT existente morre na hora")
        .isEqualTo(401);

    Api.Resp un = fn("manage-user-auth", Map.of("targetUserId", id, "action", "unban"), sa.token());
    assertThat(un.status()).isEqualTo(200);
    assertThat(un.body().path("ok").asBoolean()).isTrue();

    String novo = world.newToken(alvo.id(), alvo.email());
    assertThat(fn("log-connection", null, novo).status()).isEqualTo(200);

    Api.Resp curta =
        fn(
            "manage-user-auth",
            Map.of("targetUserId", id, "action", "set_password", "newPassword", "curta"),
            sa.token());
    assertThat(curta.status()).isEqualTo(400);
    assertThat(curta.body().path("error").asString()).contains("8 caractères");

    Api.Resp ok =
        fn(
            "manage-user-auth",
            Map.of("targetUserId", id, "action", "set_password", "newPassword", "MotDePasse#2026"),
            sa.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(fn("log-connection", null, novo).status())
        .as("troca de senha por admin revoga TODAS as sessões")
        .isEqualTo(401);
    assertThat(api.login(alvo.email(), "MotDePasse#2026").status())
        .as("login com a nova senha")
        .isEqualTo(200);
    assertThat(api.login(alvo.email(), "MotDePasse#2026-x").status()).isEqualTo(400);
  }

  @Test
  void manage_validacoes_auto_alvo_e_alvo_inexistente() throws Exception {
    World.Actor sa = world.actor("super_admin", null);
    assertThat(fn("manage-user-auth", Map.of("action", "ban"), sa.token()).status()).isEqualTo(400);
    assertThat(
            fn(
                    "manage-user-auth",
                    Map.of("targetUserId", "nao-e-uuid", "action", "ban"),
                    sa.token())
                .status())
        .isEqualTo(400);
    Api.Resp acao =
        fn(
            "manage-user-auth",
            Map.of("targetUserId", sa.id().toString(), "action", "fly"),
            sa.token());
    assertThat(acao.status()).isEqualTo(400);
    assertThat(acao.body().path("error").asString()).contains("Paramètres invalides");
    Api.Resp si =
        fn(
            "manage-user-auth",
            Map.of("targetUserId", sa.id().toString(), "action", "ban"),
            sa.token());
    assertThat(si.status()).isEqualTo(403);
    assertThat(si.body().path("error").asString()).contains("propre compte");
    Api.Resp fantasma =
        fn(
            "manage-user-auth",
            Map.of("targetUserId", java.util.UUID.randomUUID().toString(), "action", "ban"),
            sa.token());
    assertThat(fantasma.status()).isEqualTo(404);
  }

  @Test
  void manage_admin_groupe_so_na_propria_entreprise_e_nunca_outro_admin() throws Exception {
    long e1 = world.entreprise();
    long e2 = world.entreprise();
    World.Actor ag = world.actor("admin_groupe", e1);
    World.Actor mesmo = world.actor("locataire", e1);
    World.Actor outro = world.actor("locataire", e2);
    World.Actor outroAdmin = world.actor("admin_groupe", e1);
    World.Actor sa = world.actor("super_admin", e1);

    assertThat(
            fn(
                    "manage-user-auth",
                    Map.of("targetUserId", mesmo.id().toString(), "action", "ban"),
                    ag.token())
                .status())
        .isEqualTo(200);
    for (World.Actor alvo : new World.Actor[] {outro, outroAdmin, sa}) {
      Api.Resp r =
          fn(
              "manage-user-auth",
              Map.of("targetUserId", alvo.id().toString(), "action", "ban"),
              ag.token());
      assertThat(r.status()).isEqualTo(403);
      assertThat(r.body().path("error").asString()).contains("hors de votre périmètre");
    }
    assertThat(fn("log-connection", null, sa.token()).status())
        .as("super admin intacto")
        .isEqualTo(200);
  }

  @Test
  void manage_conta_inativa_nao_age_mesmo_super_admin() throws Exception {
    World.Actor inativo = world.actor("super_admin", false, null, "Inativo");
    World.Actor alvo = world.actor("locataire", null);
    assertThat(
            fn(
                    "manage-user-auth",
                    Map.of("targetUserId", alvo.id().toString(), "action", "ban"),
                    inativo.token())
                .status())
        .isEqualTo(403);
  }

  // ---- record-signature-audit -----------------------------------------------------------------

  @Test
  void audit_papel_deduzido_do_edl_e_hash_gravado() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);

    Api.Resp ok =
        fn(
            "record-signature-audit",
            Map.of("edlId", edl, "documentType", "edl", "role", "locataire"),
            loc.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("ok").asBoolean()).isTrue();
    String hash = ok.body().path("documentHash").asString();
    assertThat(hash).hasSize(64);
    Map<String, Object> linha =
        world
            .admin()
            .sql(
                "select role, signer_email, document_hash, document_type from public.signature_audit where etat_de_lieux_id = :e")
            .param("e", edl)
            .query()
            .singleRow();
    assertThat(linha)
        .containsEntry("role", "locataire")
        .containsEntry("signer_email", loc.email())
        .containsEntry("document_hash", hash)
        .containsEntry("document_type", "edl");

    // locataire declarando papel de proprietaire: recusado e nada novo gravado
    Api.Resp falso =
        fn(
            "record-signature-audit",
            Map.of("edlId", edl, "documentType", "bail", "role", "proprietaire"),
            loc.token());
    assertThat(falso.status()).isEqualTo(403);
    assertThat(falso.body().path("error").asString())
        .isEqualTo("Rôle incohérent avec cet état des lieux.");
    assertThat(
            world
                .admin()
                .sql("select count(*) from public.signature_audit where etat_de_lieux_id = :e")
                .param("e", edl)
                .query(Long.class)
                .single())
        .isEqualTo(1);

    Api.Resp prop =
        fn(
            "record-signature-audit",
            Map.of("edlId", edl, "documentType", "bail", "role", "proprietaire"),
            bailleur.token());
    assertThat(prop.status()).isEqualTo(200);
  }

  @Test
  void audit_edl_alheio_403_pela_rls_e_parametros_invalidos_400() throws Exception {
    World.Actor bailleur = world.actor("proprietaire", null);
    World.Actor loc = world.actor("locataire", null);
    World.Actor intruso = world.actor("locataire", null);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), loc.id(), imm, null, "privative", null);

    Api.Resp r =
        fn(
            "record-signature-audit",
            Map.of("edlId", edl, "documentType", "edl", "role", "locataire"),
            intruso.token());
    assertThat(r.status()).isEqualTo(403);
    assertThat(r.body().path("error").asString()).isEqualTo("Accès refusé à cet état des lieux.");
    assertThat(
            fn(
                    "record-signature-audit",
                    Map.of("documentType", "edl", "role", "locataire"),
                    loc.token())
                .status())
        .isEqualTo(400);
    assertThat(
            fn(
                    "record-signature-audit",
                    Map.of("edlId", edl, "documentType", "contrat", "role", "locataire"),
                    loc.token())
                .status())
        .isEqualTo(400);
    assertThat(
            fn(
                    "record-signature-audit",
                    Map.of("edlId", edl, "documentType", "edl", "role", "root"),
                    loc.token())
                .status())
        .isEqualTo(400);
  }

  @Test
  void audit_preneur_de_edl_commune_assina_como_locataire_e_membro_da_entreprise_como_bailleur()
      throws Exception {
    long ent = world.entreprise();
    World.Actor bailleur = world.actor("proprietaire", ent);
    World.Actor preneur = world.actor("locataire", null);
    World.Actor membro = world.actor("admin_groupe", ent);
    long imm = world.immeuble(bailleur.id(), "Imm");
    long edl = world.edl(bailleur.id(), null, imm, null, "commune", ent);
    world.preneur(edl, preneur.id());

    assertThat(
            fn(
                    "record-signature-audit",
                    Map.of("edlId", edl, "documentType", "edl", "role", "locataire"),
                    preneur.token())
                .status())
        .isEqualTo(200);
    assertThat(
            fn(
                    "record-signature-audit",
                    Map.of("edlId", edl, "documentType", "edl", "role", "proprietaire"),
                    membro.token())
                .status())
        .as("membro da entreprise (RLS permite ver) assina do lado bailleur")
        .isEqualTo(200);
  }
}
