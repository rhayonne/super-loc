package fr.habitafrance.auth.repository;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.support.World;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

/** E4d (ADVERSO, sandbox Postgres como app_api): o que a purga remove e, sobretudo, o que NÃO. */
@SpringBootTest
@ActiveProfiles("test")
class JdbcAccountPurgeRepositoryIT {
  @Autowired AccountPurgeRepository purge;
  @Autowired UserRepository users;
  @Autowired fr.habitafrance.auth.service.AccessTokenIssuer issuer;

  private World world;
  private final List<UserId> criados = new ArrayList<>();

  @BeforeEach
  void prepara() {
    world = new World(issuer);
  }

  @AfterEach
  void limpa() {
    criados.forEach(users::delete);
    world.close();
  }

  private UserId pendente(int diasDeIdade) {
    UserId id =
        users.registerPending(Email.of(PostgresIT.emailUnico()), Map.of()).userId().orElseThrow();
    criados.add(id);
    world
        .admin()
        .sql(
            "update app_auth.users set created_at = now() - make_interval(days => :d) where id = :i")
        .param("d", diasDeIdade)
        .param("i", id.value())
        .update();
    return id;
  }

  private boolean existe(UserId id) {
    return world
            .admin()
            .sql("select count(*) from app_auth.users where id = :i")
            .param("i", id.value())
            .query(Integer.class)
            .single()
        == 1;
  }

  @Test
  void remove_so_a_pendente_antiga_e_preserva_confirmada_e_recente() {
    UserId velha = pendente(10);
    UserId recente = pendente(1);
    UserId confirmada =
        users.create(Email.of(PostgresIT.emailUnico()), PostgresIT.HASH, Map.of(), false);
    criados.add(confirmada);
    world
        .admin()
        .sql("update app_auth.users set created_at = now() - interval '40 days' where id = :i")
        .param("i", confirmada.value())
        .update();

    int removidas = purge.purgeUnconfirmed(Duration.ofDays(7), 1000);

    assertThat(removidas).isGreaterThanOrEqualTo(1);
    assertThat(existe(velha)).isFalse();
    assertThat(existe(recente)).isTrue();
    assertThat(existe(confirmada)).isTrue();
    assertThat(purge.purgeUnconfirmed(Duration.ofDays(7), 1000)).as("idempotente").isZero();
  }

  @Test
  void janela_menor_que_1_dia_e_recusada_pelo_proprio_banco() {
    UserId recente = pendente(0);
    assertThatThrownBy(() -> purge.purgeUnconfirmed(Duration.ofHours(1), 10))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(existe(recente)).isTrue();
  }
}
