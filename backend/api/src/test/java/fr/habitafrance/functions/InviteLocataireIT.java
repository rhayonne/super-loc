package fr.habitafrance.functions;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.atLeast;
import static org.mockito.Mockito.verify;

import fr.habitafrance.shared.mail.MailMessage;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;

/**
 * invite-locataire (create/resend/del/test): HTTP + banco real; link de uso único só por e-mail.
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class InviteLocataireIT extends FunctionsHttpSupport {
  private static final Pattern OTT = Pattern.compile("ott=([A-Za-z0-9_-]+)&k=([a-z]+)");

  private List<MailMessage> enviados() {
    ArgumentCaptor<MailMessage> cap = ArgumentCaptor.forClass(MailMessage.class);
    verify(smtp, atLeast(0)).send(cap.capture());
    return new ArrayList<>(cap.getAllValues());
  }

  private String[] ultimoOtt() {
    MailMessage m = enviados().getLast();
    Matcher mt = OTT.matcher(m.text());
    assertThat(mt.find()).as("link de uso único no e-mail").isTrue();
    return new String[] {mt.group(1), mt.group(2)};
  }

  private Map<String, Object> corpo(String email) {
    Map<String, Object> b = new HashMap<>();
    b.put("fullName", "Léa Martin");
    b.put("email", email);
    b.put("phone", "+33" + (600000000 + (int) (Math.random() * 99999999)));
    b.put("dateOfBirth", "1999-01-02");
    b.put("immeubleNom", "Résidence <b>Soleil</b>");
    b.put("chambreNom", "Chambre 3");
    b.put("dateEntree", "2026-12-01");
    b.put("redirectTo", "http://localhost:44785/");
    return b;
  }

  private String novoEmail() {
    return "inv-" + UUID.randomUUID() + "@example.fr";
  }

  @Test
  void create_liga_ao_bailleur_envia_link_de_uso_unico_e_nunca_devolve_link_nem_senha()
      throws Exception {
    World.Actor prop = world.actor("proprietaire", true, null, "Mme Dupont");
    String email = novoEmail();
    Api.Resp r = fn("invite-locataire", corpo(email), prop.token());
    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body().path("emailSent").asBoolean()).isTrue();
    String userId = r.body().path("userId").asString();
    assertThat(userId).isNotBlank();
    assertThat(r.raw()).doesNotContain("ott=").doesNotContain("token").doesNotContain("password");
    world.registerUser(UUID.fromString(userId));

    Map<String, Object> linha =
        world
            .admin()
            .sql(
                "select invited_by_proprietaire_id::text ib, invitation_email_sent sent, phone, date_of_birth::text dob from public.\"Users_Client\" where id = :id")
            .param("id", UUID.fromString(userId))
            .query()
            .singleRow();
    assertThat(linha)
        .containsEntry("ib", prop.id().toString())
        .containsEntry("sent", true)
        .containsEntry("dob", "1999-01-02");
    assertThat((String) linha.get("phone")).startsWith("+33");

    MailMessage m = enviados().getFirst();
    assertThat(m.to().value()).isEqualTo(email);
    assertThat(m.subject()).contains("Mme Dupont");
    assertThat(m.html()).doesNotContain("<b>Soleil</b>").contains("Date de l'état des lieux");
    assertThat(m.text()).doesNotContainIgnoringCase("mot de passe temporaire");
    assertThat(ultimoOtt()[1]).isEqualTo("invite");

    // o link funciona UMA vez e a conta nasce needs_completion
    String[] t = ultimoOtt();
    Api.Resp red = api.post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
    assertThat(red.status()).isEqualTo(200);
    assertThat(red.body().path("needs_completion").asBoolean()).isTrue();
    assertThat(api.post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1])).code())
        .isEqualTo("otp_expired");
  }

  @Test
  void create_proprietaire_nao_convida_em_nome_de_outro_e_super_admin_pode() throws Exception {
    World.Actor prop = world.actor("proprietaire", null);
    World.Actor outro = world.actor("proprietaire", null);
    World.Actor sa = world.actor("super_admin", null);
    Map<String, Object> b1 = corpo(novoEmail());
    b1.put("proprietaireId", outro.id().toString());
    Api.Resp r1 = fn("invite-locataire", b1, prop.token());
    UUID u1 = UUID.fromString(r1.body().path("userId").asString());
    world.registerUser(u1);
    Map<String, Object> b2 = corpo(novoEmail());
    b2.put("proprietaireId", outro.id().toString());
    UUID u2 =
        UUID.fromString(fn("invite-locataire", b2, sa.token()).body().path("userId").asString());
    world.registerUser(u2);
    String sql = "select invited_by_proprietaire_id from public.\"Users_Client\" where id = :id";
    assertThat(world.admin().sql(sql).param("id", u1).query(UUID.class).single())
        .isEqualTo(prop.id());
    assertThat(world.admin().sql(sql).param("id", u2).query(UUID.class).single())
        .isEqualTo(outro.id());
  }

  @Test
  void create_recusado_a_quem_nao_e_gestor_ativo_duplicado_400_e_mailTo_fora_do_gate_ignorado()
      throws Exception {
    World.Actor loc = world.actor("locataire", null);
    World.Actor espera = world.actor("proprietaire", false, null, "Em espera");
    for (World.Actor a : new World.Actor[] {loc, espera}) {
      Api.Resp r = fn("invite-locataire", corpo(novoEmail()), a.token());
      assertThat(r.status()).isEqualTo(403);
    }
    assertThat(enviados()).isEmpty();

    World.Actor prop = world.actor("proprietaire", null);
    String email = novoEmail();
    Map<String, Object> b = corpo(email);
    b.put("mailTo", "atacante@evil.fr");
    Api.Resp ok = fn("invite-locataire", b, prop.token());
    world.registerUser(UUID.fromString(ok.body().path("userId").asString()));
    assertThat(enviados().getFirst().to().value()).as("link vai ao e-mail real").isEqualTo(email);

    Map<String, Object> dup = corpo(email);
    Api.Resp d = fn("invite-locataire", dup, prop.token());
    assertThat(d.status()).isEqualTo(400);
    assertThat(d.body().path("error").asString())
        .isEqualTo("Un compte avec cet e-mail existe déjà.");
    Api.Resp semNome = fn("invite-locataire", Map.of("email", novoEmail()), prop.token());
    assertThat(semNome.status()).isEqualTo(400);
    assertThat(semNome.body().path("error").asString())
        .isEqualTo("fullName et email sont obligatoires.");
  }

  @Test
  void resend_invalida_o_link_anterior_e_so_o_bailleur_que_convidou_pode() throws Exception {
    World.Actor prop = world.actor("proprietaire", null);
    World.Actor outro = world.actor("proprietaire", null);
    Api.Resp c = fn("invite-locataire", corpo(novoEmail()), prop.token());
    String alvo = c.body().path("userId").asString();
    world.registerUser(UUID.fromString(alvo));
    String[] primeiro = ultimoOtt();

    Api.Resp negado = fn("invite-locataire", Map.of("resend", true, "userId", alvo), outro.token());
    assertThat(negado.status()).isEqualTo(403);
    assertThat(negado.body().path("error").asString())
        .isEqualTo("Vous n'avez pas autorité sur ce compte.");

    Api.Resp ok =
        fn(
            "invite-locataire",
            Map.of("resend", true, "userId", alvo, "email", "atacante@evil.fr"),
            prop.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("emailSent").asBoolean()).isTrue();
    assertThat(ok.raw()).doesNotContain("ott=");
    String[] segundo = ultimoOtt();
    assertThat(enviados().getLast().subject()).startsWith("Rappel");
    assertThat(api.post("/auth/v1/redeem", Map.of("token", primeiro[0])).code())
        .isEqualTo("otp_expired");
    assertThat(api.post("/auth/v1/redeem", Map.of("token", segundo[0])).status()).isEqualTo(200);
    assertThat(enviados().getLast().to().value()).isNotEqualTo("atacante@evil.fr");

    assertThat(fn("invite-locataire", Map.of("resend", true), prop.token()).status())
        .isEqualTo(400);
    assertThat(
            fn(
                    "invite-locataire",
                    Map.of("resend", true, "userId", UUID.randomUUID().toString()),
                    prop.token())
                .status())
        .isEqualTo(404);
  }

  @Test
  void resend_de_conta_ativada_super_admin_recebe_redefinicao_proprietario_nao() throws Exception {
    World.Actor sa = world.actor("super_admin", null);
    World.Actor prop = world.actor("proprietaire", null);
    World.Actor ativo = world.actor("locataire", null); // needs_completion=false
    assertThat(
            fn(
                    "invite-locataire",
                    Map.of("resend", true, "userId", ativo.id().toString()),
                    prop.token())
                .status())
        .isEqualTo(403);
    Api.Resp r =
        fn("invite-locataire", Map.of("resend", true, "userId", ativo.id().toString()), sa.token());
    assertThat(r.status()).isEqualTo(200);
    MailMessage m = enviados().getLast();
    assertThat(m.to().value()).isEqualTo(ativo.email());
    assertThat(m.subject()).startsWith("Réinitialisation");
    assertThat(ultimoOtt()[1]).isEqualTo("recovery");
  }

  @Test
  void del_anula_convite_pendente_mas_nunca_conta_ativada_com_contrato_ou_de_outro()
      throws Exception {
    World.Actor prop = world.actor("proprietaire", null);
    World.Actor outro = world.actor("proprietaire", null);
    Api.Resp c = fn("invite-locataire", corpo(novoEmail()), prop.token());
    UUID alvo = UUID.fromString(c.body().path("userId").asString());
    world.registerUser(alvo);

    assertThat(
            fn("invite-locataire", Map.of("del", true, "userId", alvo.toString()), outro.token())
                .status())
        .isEqualTo(403);
    Api.Resp ok =
        fn("invite-locataire", Map.of("del", true, "userId", alvo.toString()), prop.token());
    assertThat(ok.status()).isEqualTo(200);
    assertThat(ok.body().path("deleted").asBoolean()).isTrue();
    assertThat(
            world
                .admin()
                .sql("select count(*) from public.\"Users_Client\" where id = :id")
                .param("id", alvo)
                .query(Long.class)
                .single())
        .isZero();

    World.Actor ativo = world.actor("locataire", null);
    world
        .admin()
        .sql("update public.\"Users_Client\" set invited_by_proprietaire_id = :p where id = :id")
        .param("p", prop.id())
        .param("id", ativo.id())
        .update();
    Api.Resp ja =
        fn("invite-locataire", Map.of("del", true, "userId", ativo.id().toString()), prop.token());
    assertThat(ja.status()).isEqualTo(400);
    assertThat(ja.body().path("error").asString()).contains("déjà activé");
  }

  @Test
  void test_mode_so_super_admin_resposta_com_as_chaves_do_painel_e_sem_conta_nova()
      throws Exception {
    World.Actor sa = world.actor("super_admin", null);
    World.Actor prop = world.actor("proprietaire", null);
    Api.Resp negado =
        fn("invite-locataire", Map.of("test", true, "email", "t@example.fr"), prop.token());
    assertThat(negado.status()).isEqualTo(403);
    assertThat(enviados()).isEmpty();

    long antes =
        world.admin().sql("select count(*) from app_auth.users").query(Long.class).single();
    Api.Resp r =
        fn(
            "invite-locataire",
            Map.of(
                "test",
                true,
                "email",
                "t@example.fr",
                "emailType",
                "reset",
                "redirectTo",
                "http://localhost:44785/"),
            sa.token());
    assertThat(r.status()).isEqualTo(200);
    for (String k :
        new String[] {
          "ok",
          "test",
          "emailType",
          "recipient",
          "subject",
          "activationLink",
          "activationLinkIsPlaceholder",
          "smtpConfigured",
          "requestedBy",
          "durationMs",
          "timestamp"
        }) {
      assertThat(r.body().has(k)).as(k).isTrue();
    }
    assertThat(r.body().path("activationLinkIsPlaceholder").asBoolean()).isTrue();
    assertThat(r.body().path("activationLink").asString()).doesNotContain("ott=");
    assertThat(world.admin().sql("select count(*) from app_auth.users").query(Long.class).single())
        .isEqualTo(antes);
    assertThat(fn("invite-locataire", Map.of("test", true), sa.token()).status()).isEqualTo(400);
  }
}
