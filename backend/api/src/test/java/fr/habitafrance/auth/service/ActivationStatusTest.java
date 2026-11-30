package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class ActivationStatusTest {
  private final UserRepository users = mock(UserRepository.class);

  private AuthUser user(UserId id, boolean needs, boolean apagado) {
    AuthUser base = Fx.user(id);
    return new AuthUser(
        id,
        base.email(),
        base.passwordHash(),
        Optional.empty(),
        Optional.empty(),
        apagado ? Optional.of(Instant.now()) : Optional.empty(),
        needs,
        base.emailConfirmedAt(),
        base.displayMeta(),
        base.createdAt(),
        base.updatedAt(),
        base.lastSignInAt());
  }

  @Test
  void so_contas_existentes_que_ainda_precisam_concluir_o_cadastro() {
    UserId pendente = new UserId(UUID.randomUUID());
    UserId ativo = new UserId(UUID.randomUUID());
    UserId apagado = new UserId(UUID.randomUUID());
    UserId fantasma = new UserId(UUID.randomUUID());
    when(users.findById(pendente)).thenReturn(Optional.of(user(pendente, true, false)));
    when(users.findById(ativo)).thenReturn(Optional.of(user(ativo, false, false)));
    when(users.findById(apagado)).thenReturn(Optional.of(user(apagado, true, true)));
    when(users.findById(fantasma)).thenReturn(Optional.empty());
    Set<UserId> r =
        new DefaultActivationStatus(users).pending(List.of(pendente, ativo, apagado, fantasma));
    assertThat(r).containsExactly(pendente);
  }
}
