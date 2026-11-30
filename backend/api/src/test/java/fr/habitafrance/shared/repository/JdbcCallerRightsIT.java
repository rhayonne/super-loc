package fr.habitafrance.shared.repository;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.support.World;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.ActiveProfiles;

/**
 * O papel e os claims valem SÓ dentro da transação READ ONLY e nunca vazam para a conexão do pool:
 * se vazassem, a próxima requisição rodaria como o usuário anterior.
 */
@SpringBootTest
@ActiveProfiles("test")
class JdbcCallerRightsIT {
  @Autowired CallerRights rights;
  @Autowired JdbcClient jdbc;
  @Autowired AccessTokenIssuer issuer;

  private String papelEClaims() {
    return jdbc.sql(
            "select current_user || '|' || coalesce(current_setting('request.jwt.claims', true), '')")
        .query(String.class)
        .single();
  }

  @Test
  void dentro_e_authenticated_com_auth_uid_e_depois_volta_a_app_api_sem_claims() {
    UUID quem = UUID.randomUUID();
    String dentro =
        rights.read(
            quem,
            db ->
                db.sql("select current_user || '|' || coalesce(auth.uid()::text, '')")
                    .query(String.class)
                    .single());
    assertThat(dentro).isEqualTo("authenticated|" + quem);
    assertThat(papelEClaims()).isEqualTo("app_api|");
  }

  @Test
  void depois_de_uma_excecao_a_conexao_volta_limpa() {
    for (int i = 0; i < 12; i++) { // percorre as conexões do pool
      assertThatThrownBy(
              () ->
                  rights.read(
                      UUID.randomUUID(),
                      db -> {
                        throw new IllegalStateException("falha no meio");
                      }))
          .isInstanceOf(IllegalStateException.class);
      assertThat(papelEClaims()).isEqualTo("app_api|");
    }
  }

  @Test
  void a_transacao_e_somente_leitura_nenhuma_escrita_passa() {
    assertThatThrownBy(
            () ->
                rights.read(
                    UUID.randomUUID(),
                    db -> db.sql("update public.\"Users_Client\" set full_name = 'x'").update()))
        .isInstanceOf(org.springframework.dao.DataAccessException.class);
    assertThatThrownBy(
            () ->
                rights.read(
                    UUID.randomUUID(),
                    db ->
                        db.sql("select app_auth.user_delete(gen_random_uuid())")
                            .query()
                            .listOfRows()))
        .as("authenticated não executa app_auth")
        .isInstanceOf(org.springframework.dao.DataAccessException.class);
  }

  private long visiveis(UUID quem, long edl) {
    Long n =
        rights.read(
            quem,
            db ->
                db.sql("select count(*) from public.etat_de_lieux where id = :id")
                    .param("id", edl)
                    .query(Long.class)
                    .single());
    return n;
  }

  @Test
  void a_rls_decide_o_que_cada_um_ve() {
    try (World w = new World(issuer)) {
      World.Actor bailleur = w.actor("proprietaire", null);
      World.Actor loc = w.actor("locataire", null);
      World.Actor outro = w.actor("locataire", null);
      long imm = w.immeuble(bailleur.id(), "Immeuble RLS");
      long edl = w.edl(bailleur.id(), loc.id(), imm, null, "privative", null);
      assertThat(visiveis(loc.id(), edl)).isEqualTo(1);
      assertThat(visiveis(bailleur.id(), edl)).isEqualTo(1);
      assertThat(visiveis(outro.id(), edl)).as("locataire alheio não vê o EDL").isZero();
    }
  }

  @Test
  void app_api_nao_le_tabelas_direto_so_funcoes() {
    assertThatThrownBy(
            () ->
                jdbc.sql("select count(*) from public.\"Users_Client\"").query(Long.class).single())
        .isInstanceOf(org.springframework.dao.DataAccessException.class);
    assertThatThrownBy(
            () -> jdbc.sql("select count(*) from public.etat_de_lieux").query(Long.class).single())
        .isInstanceOf(org.springframework.dao.DataAccessException.class);
    assertThatThrownBy(
            () ->
                jdbc.sql("insert into public.connection_logs (user_id) values (gen_random_uuid())")
                    .update())
        .isInstanceOf(org.springframework.dao.DataAccessException.class);
    assertThat(
            jdbc.sql("select pg_has_role('app_api','service_role','member')")
                .query(Boolean.class)
                .single())
        .as("app_api NÃO é service_role")
        .isFalse();
  }
}
