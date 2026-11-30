package fr.habitafrance.auth.http;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.shared.mail.MailSender;
import fr.habitafrance.shared.ratelimit.RateLimiter;
import fr.habitafrance.support.Api;
import fr.habitafrance.support.World;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/**
 * E4d (ADVERSO, ponta a ponta): o perfil de negócio (Users_Client) e o aviso aos super admins só
 * nascem DEPOIS de o dono confirmar o e-mail; um telefone já usado por outro locataire não pode
 * travar nem denunciar nada na confirmação.
 */
@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
class PerfilNaConfirmacaoIT extends AuthHttpSupport {
  @MockitoBean(name = "backgroundMailSender")
  MailSender mail;

  @Autowired RateLimiter limiter;
  @Autowired AccessTokenIssuer issuer;

  private World world;

  @BeforeEach
  void prepara() {
    limiter.reset();
    world = new World(issuer);
  }

  @AfterEach
  void fecha() {
    world.close();
  }

  private int perfis(String email) {
    return world
        .admin()
        .sql("select count(*) from public.\"Users_Client\" where email = :e")
        .param("e", email)
        .query(Integer.class)
        .single();
  }

  private int avisos(String email) {
    return world
        .admin()
        .sql(
            "select count(*) from public.\"Notifications\" n join public.\"Users_Client\" u "
                + "on u.id = n.proprietaire_id where n.type = 'nouveau_proprietaire' and u.email = :e")
        .param("e", email)
        .query(Integer.class)
        .single();
  }

  /** Resgata o link do e-mail enviado a {@code email} (sessão limitada). */
  private Api.Resp resgata(String email) throws Exception {
    String[] t = ottDoTexto(ultimoEmail(backgroundMock, email));
    return api().post("/auth/v1/redeem", Map.of("token", t[0], "kind", t[1]));
  }

  @Test
  void proprietaire_so_ganha_perfil_inativo_e_avisa_os_super_admins_depois_de_confirmar()
      throws Exception {
    World.Actor admin = world.actor("super_admin", null);
    String email = email();
    assertThat(
            api()
                .signupEmailOnly(
                    email,
                    Map.of("full_name", "[x](http://evil) Dono", "type_code", "proprietaire"))
                .status())
        .isEqualTo(200);
    registra(email);
    assertThat(perfis(email)).as("sem perfil antes de confirmar").isZero();
    assertThat(avisos(email)).isZero();

    assertThat(resgata(email).status()).isEqualTo(200);

    assertThat(perfis(email)).isEqualTo(1);
    assertThat(
            world
                .admin()
                .sql("select active from public.\"Users_Client\" where email = :e")
                .param("e", email)
                .query(Boolean.class)
                .single())
        .as("proprietaire nasce inativo, como antes")
        .isFalse();
    List<String> corpos =
        world
            .admin()
            .sql(
                "select n.body from public.\"Notifications\" n where n.recipient_id = :a "
                    + "and n.type = 'nouveau_proprietaire'")
            .param("a", admin.id())
            .query(String.class)
            .list();
    assertThat(corpos).hasSize(1);
    assertThat(corpos.getFirst()).doesNotContain("[x](").contains("\\[x\\]");
  }

  @Test
  void telefone_de_outro_locataire_ativo_nao_trava_nao_denuncia_e_a_conta_segue_normal()
      throws Exception {
    String fone = "+3369" + (1000000 + (int) (Math.random() * 8999999));
    World.Actor dono = world.actor("locataire", null);
    world
        .admin()
        .sql("update public.\"Users_Client\" set phone = :p where id = :i")
        .param("p", fone)
        .param("i", dono.id())
        .update();

    String normal = email();
    assertThat(api().signupEmailOnly(normal, Map.of("full_name", "Normal")).status())
        .isEqualTo(200);
    registra(normal);
    Api.Resp respNormal = resgata(normal);

    String duplicado = email();
    assertThat(
            api()
                .signupEmailOnly(duplicado, Map.of("full_name", "Duplicado", "phone", fone))
                .status())
        .as("o cadastro não revela que o número já existe")
        .isEqualTo(200);
    registra(duplicado);
    Api.Resp respDuplicado = resgata(duplicado);

    assertThat(respDuplicado.status()).isEqualTo(respNormal.status()).isEqualTo(200);
    assertThat(fieldNames(respDuplicado)).isEqualTo(fieldNames(respNormal));
    assertThat(perfis(duplicado)).isEqualTo(1);
    assertThat(
            world
                .admin()
                .sql("select phone from public.\"Users_Client\" where email = :e")
                .param("e", duplicado)
                .query(String.class)
                .optional())
        .as("perfil sem o telefone duplicado")
        .isEmpty();
    // não ficou travada: define a primeira senha e entra
    assertThat(
            api().setPassword(respDuplicado.body().path("access_token").asString(), SENHA).status())
        .isEqualTo(200);
    loginDelay.reset();
    assertThat(api().login(duplicado, SENHA).status()).isEqualTo(200);
  }

  private static List<String> fieldNames(Api.Resp r) {
    return r.body().propertyNames().stream().sorted().toList();
  }
}
