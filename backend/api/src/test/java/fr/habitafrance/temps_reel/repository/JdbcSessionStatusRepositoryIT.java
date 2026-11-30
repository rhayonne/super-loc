package fr.habitafrance.temps_reel.repository;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.service.AccessTokenIssuer;
import fr.habitafrance.support.World;
import fr.habitafrance.support.World.Actor;
import fr.habitafrance.temps_reel.model.SessionRef;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

/**
 * A validação em lote usa as MESMAS regras de session_valid: normal sim; limitada, revogada, banido
 * e alheia não.
 */
@SpringBootTest
@ActiveProfiles("test")
class JdbcSessionStatusRepositoryIT {
  @Autowired SessionStatusRepository repo;
  @Autowired AccessTokenIssuer issuer;
  World world;

  @BeforeEach
  void abre() {
    world = new World(issuer);
  }

  @AfterEach
  void fecha() {
    world.close();
  }

  @Test
  void lote_misto() {
    Actor a = world.actor("locataire", null);
    Actor b = world.actor("locataire", null);
    Actor c = world.actor("locataire", null);
    Actor d = world.actor("locataire", null);
    UUID ok = world.newSessionId(a.id(), "password");
    UUID limitada = world.newSessionId(b.id(), "confirmation");
    UUID revogada = world.newSessionId(c.id(), "password");
    world
        .admin()
        .sql("select app_auth.revoke_sessions(:u, :s, 'local', 't')")
        .param("u", c.id())
        .param("s", revogada)
        .query()
        .listOfRows();
    UUID banido = world.newSessionId(d.id(), "password");
    world
        .admin()
        .sql("update app_auth.users set banned_until = now() + interval '1 day' where id = :u")
        .param("u", d.id())
        .update();

    var valid =
        repo.stillValid(
            List.of(
                new SessionRef(ok, a.id()),
                new SessionRef(limitada, b.id()),
                new SessionRef(revogada, c.id()),
                new SessionRef(banido, d.id()),
                new SessionRef(ok, b.id()), // sessão de A atribuída a outro dono
                new SessionRef(UUID.randomUUID(), a.id())));
    assertThat(valid).containsExactly(ok);
  }

  @Test
  void lote_vazio_nao_consulta() {
    assertThat(repo.stillValid(List.of())).isEmpty();
  }
}
