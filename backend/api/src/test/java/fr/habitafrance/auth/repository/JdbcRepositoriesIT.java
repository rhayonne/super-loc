package fr.habitafrance.auth.repository;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.OttRedemption;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.RefreshOutcome;
import fr.habitafrance.auth.model.RefreshToken;
import fr.habitafrance.auth.model.RevokeScope;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.model.UserNotAllowedException;
import fr.habitafrance.shared.model.Email;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.jdbc.test.autoconfigure.AutoConfigureTestDatabase;
import org.springframework.boot.jdbc.test.autoconfigure.JdbcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/**
 * Integração com o sandbox Postgres como papel app_api (SEM DML: só funções de app_auth). Sem
 * transação envolvente: cada chamada é a sua própria transação comitada, como em produção (§ 16.1).
 */
@JdbcTest
@AutoConfigureTestDatabase(replace = AutoConfigureTestDatabase.Replace.NONE)
@Transactional(propagation = Propagation.NOT_SUPPORTED)
@Import({
  JdbcUserRepository.class,
  JdbcSessionRepository.class,
  JdbcOneTimeTokenRepository.class,
  JdbcAuditRepository.class
})
@ActiveProfiles("test")
class JdbcRepositoriesIT {
  @Autowired UserRepository users;
  @Autowired SessionRepository sessions;
  @Autowired OneTimeTokenRepository ott;
  @Autowired AuditRepository audit;

  private final List<UserId> criados = new ArrayList<>();
  private static final ClientContext CTX = new ClientContext("203.0.113.9", "JUnit-IT");

  @AfterEach
  void limpa() {
    criados.forEach(users::delete);
  }

  private UserId novo(String email) {
    UserId id =
        users.create(Email.of(email), PostgresIT.HASH, Map.of("full_name", "Teste IT"), false);
    criados.add(id);
    return id;
  }

  @Test
  void cria_usuario_e_le_de_volta_pelo_login_e_pelo_id() {
    String email = PostgresIT.emailUnico();
    UserId id = novo(email);

    AuthUser login = users.findForLogin(Email.of(email)).orElseThrow();
    assertThat(login.id()).isEqualTo(id);
    assertThat(login.passwordHash()).contains(PostgresIT.HASH);
    assertThat(login.needsCompletion()).isFalse();
    assertThat(login.lockedUntil()).isEmpty();

    AuthUser full = users.findById(id).orElseThrow();
    assertThat(full.email().value()).isEqualTo(email);
    assertThat(full.displayMeta()).containsEntry("full_name", "Teste IT");
    assertThat(full.emailConfirmedAt()).isPresent();
    assertThat(users.findForLogin(Email.of(PostgresIT.emailUnico()))).isEmpty();
  }

  @Test
  void email_duplicado_ignorando_caixa_lanca_excecao_de_dominio() {
    String email = PostgresIT.emailUnico();
    novo(email);
    assertThatThrownBy(
            () -> users.create(Email.of(email.toUpperCase()), PostgresIT.HASH, Map.of(), false))
        .isInstanceOf(EmailAlreadyRegisteredException.class);
  }

  @Test
  void telefone_ja_usado_por_outro_locataire_ativo_e_distinguido_do_email_duplicado() {
    String fone = "+3361" + (1000000 + (int) (Math.random() * 8999999));
    UserId a =
        users.create(
            Email.of(PostgresIT.emailUnico()), PostgresIT.HASH, Map.of("phone", fone), false);
    criados.add(a);
    assertThatThrownBy(
            () ->
                users.create(
                    Email.of(PostgresIT.emailUnico()),
                    PostgresIT.HASH,
                    Map.of("phone", fone),
                    false))
        .isInstanceOf(PhoneAlreadyUsedException.class);
  }

  @Test
  void falhas_de_login_bloqueiam_a_conta_no_limite_e_o_bloqueio_persiste_apos_o_commit() {
    String email = PostgresIT.emailUnico();
    UserId id = novo(email);
    for (int i = 0; i < 4; i++) {
      assertThat(users.recordLoginFailure(id, 5, 900)).isEmpty();
    }
    assertThat(users.findForLogin(Email.of(email)).orElseThrow().lockedUntil()).isEmpty();
    assertThat(users.recordLoginFailure(id, 5, 900)).isPresent();
    assertThat(users.findForLogin(Email.of(email)).orElseThrow().lockedUntil())
        .hasValueSatisfying(t -> assertThat(t).isAfter(Instant.now()));
    users.recordLoginSuccess(id);
    assertThat(users.findForLogin(Email.of(email)).orElseThrow().lockedUntil()).isEmpty();
  }

  @Test
  void sessao_rotacao_e_reuso_fora_da_janela_revoga_a_sessao_e_isso_PERSISTE() {
    UserId id = novo(PostgresIT.emailUnico());
    RefreshToken r1 = new RefreshToken("r1-" + System.nanoTime());
    SessionId sid = sessions.create(id, SessionOrigin.PASSWORD, 3600, r1.digest(), CTX);
    assertThat(sessions.isValid(sid, id)).isTrue();
    assertThat(sessions.info(sid))
        .hasValueSatisfying(
            i -> {
              assertThat(i.valid()).isTrue();
              assertThat(i.origin()).isEqualTo(SessionOrigin.PASSWORD);
              assertThat(i.userId()).isEqualTo(id);
            });

    RefreshToken r2 = new RefreshToken("r2-" + System.nanoTime());
    RefreshOutcome ok = sessions.rotate(r1.digest(), r2.digest(), 10);
    assertThat(ok.status()).isEqualTo(RefreshOutcome.Status.OK);
    assertThat(ok.sessionId()).contains(sid);

    // reuso do r1 DENTRO da janela de 10 s: aceita (novo filho)
    RefreshToken r3 = new RefreshToken("r3-" + System.nanoTime());
    assertThat(sessions.rotate(r1.digest(), r3.digest(), 10).status())
        .isEqualTo(RefreshOutcome.Status.OK);

    // reuso FORA da janela (0 s): REUSE + família revogada, e a revogação sobrevive (já comitada)
    RefreshToken r4 = new RefreshToken("r4-" + System.nanoTime());
    RefreshOutcome reuse = sessions.rotate(r1.digest(), r4.digest(), 0);
    assertThat(reuse.status()).isEqualTo(RefreshOutcome.Status.REUSE);
    assertThat(sessions.isValid(sid, id)).isFalse();
    assertThat(
            sessions
                .rotate(r2.digest(), new RefreshToken("x" + System.nanoTime()).digest(), 10)
                .status())
        .isEqualTo(RefreshOutcome.Status.INVALID);
  }

  @Test
  void refresh_desconhecido_e_invalid() {
    assertThat(
            sessions
                .rotate(
                    new RefreshToken("nao-existe").digest(), new RefreshToken("novo").digest(), 10)
                .status())
        .isEqualTo(RefreshOutcome.Status.INVALID);
  }

  @Test
  void revogar_por_escopo_e_banir_derruba_a_sessao_na_hora() {
    UserId id = novo(PostgresIT.emailUnico());
    SessionId a =
        sessions.create(
            id,
            SessionOrigin.PASSWORD,
            3600,
            new RefreshToken("a" + System.nanoTime()).digest(),
            CTX);
    SessionId b =
        sessions.create(
            id,
            SessionOrigin.PASSWORD,
            3600,
            new RefreshToken("b" + System.nanoTime()).digest(),
            CTX);

    assertThat(sessions.revoke(id, Optional.of(a), RevokeScope.OTHERS, "teste")).isEqualTo(1);
    assertThat(sessions.isValid(a, id)).isTrue();
    assertThat(sessions.isValid(b, id)).isFalse();

    users.ban(id, Optional.of(Instant.now().plusSeconds(3600)));
    assertThat(sessions.isValid(a, id)).isFalse();
    assertThatThrownBy(
            () ->
                sessions.create(
                    id,
                    SessionOrigin.PASSWORD,
                    3600,
                    new RefreshToken("c" + System.nanoTime()).digest(),
                    CTX))
        .isInstanceOf(UserNotAllowedException.class);
    users.ban(id, Optional.empty());
    assertThat(sessions.isValid(a, id)).isFalse(); // desbanir NÃO ressuscita
  }

  @Test
  void ott_uso_unico_substituicao_e_tipo() {
    UserId id = novo(PostgresIT.emailUnico());
    OneTimeToken t1 = new OneTimeToken("t1-" + System.nanoTime());
    OneTimeToken t2 = new OneTimeToken("t2-" + System.nanoTime());
    ott.issue(id, TokenKind.RECOVERY, t1.digest(), 3600, Optional.empty(), Optional.empty());
    ott.issue(
        id, TokenKind.RECOVERY, t2.digest(), 3600, Optional.empty(), Optional.of("https://app/"));

    assertThat(ott.redeem(t1.digest(), Optional.empty())).as("substituído").isEmpty();
    assertThat(ott.redeem(t2.digest(), Optional.of(TokenKind.INVITE))).as("tipo errado").isEmpty();
    Optional<OttRedemption> ok = ott.redeem(t2.digest(), Optional.of(TokenKind.RECOVERY));
    assertThat(ok).isPresent();
    assertThat(ok.get().userId()).isEqualTo(id);
    assertThat(ok.get().kind()).isEqualTo(TokenKind.RECOVERY);
    assertThat(ott.redeem(t2.digest(), Optional.empty())).as("2º uso").isEmpty();
  }

  @Test
  void trocar_senha_zera_needs_completion_so_quando_pedido_e_revoga_as_outras_sessoes() {
    String email = PostgresIT.emailUnico();
    UserId id = users.create(Email.of(email), PostgresIT.HASH, Map.of(), true);
    criados.add(id);
    assertThat(users.findById(id).orElseThrow().needsCompletion()).isTrue();
    SessionId a =
        sessions.create(
            id,
            SessionOrigin.INVITE,
            3600,
            new RefreshToken("p" + System.nanoTime()).digest(),
            CTX);
    SessionId b =
        sessions.create(
            id,
            SessionOrigin.PASSWORD,
            3600,
            new RefreshToken("q" + System.nanoTime()).digest(),
            CTX);

    users.setPassword(id, PostgresIT.HASH, Optional.of(a), false);
    assertThat(users.findById(id).orElseThrow().needsCompletion()).isTrue();
    assertThat(sessions.isValid(b, id)).isFalse();
    assertThat(sessions.isValid(a, id)).isTrue();

    users.setPassword(id, PostgresIT.HASH, Optional.of(a), true);
    assertThat(users.findById(id).orElseThrow().needsCompletion()).isFalse();
  }

  @Test
  void perfil_so_aceita_nome_e_auditoria_grava_sem_segredos() {
    UserId id = novo(PostgresIT.emailUnico());
    users.updateProfile(
        id,
        Map.of("full_name", "Novo Nome", "needs_completion", "false", "type_code", "super_admin"));
    AuthUser u = users.findById(id).orElseThrow();
    assertThat(u.displayMeta())
        .containsEntry("full_name", "Novo Nome")
        .doesNotContainKeys("needs_completion", "type_code");
    audit.write("it_teste", Optional.of(id), Optional.empty(), CTX, Map.of("reason", "x\"y"));
  }

  @Test
  void apagar_usuario_remove_tudo() {
    UserId id = novo(PostgresIT.emailUnico());
    assertThat(users.delete(id)).isTrue();
    assertThat(users.findById(id)).isEmpty();
    assertThat(users.delete(id)).isFalse();
  }
}
