package fr.habitafrance.auth.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.model.UserNotFoundException;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.auth.support.Fx;
import fr.habitafrance.shared.error.ApiException;
import java.time.Duration;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class AccountCommandsTest {
  @Mock UserRepository users;
  @Mock PasswordHasher hasher;
  @Mock AuditTrail audit;

  private final UserId alvo = new UserId(UUID.randomUUID());
  private final UserId ator = new UserId(UUID.randomUUID());

  private DefaultAccountCommands commands() {
    return new DefaultAccountCommands(users, hasher, audit, Fx.RELOGIO);
  }

  @Test
  void ban_dura_cem_anos_e_e_auditado() {
    commands().ban(alvo, ator, Fx.CTX);
    verify(users).ban(alvo, Optional.of(Fx.AGORA.plus(Duration.ofHours(876_600))));
    verify(audit).record(eq("admin_ban"), eq(Optional.of(alvo)), eq(Fx.CTX), any());
  }

  @Test
  void unban_remove_o_bloqueio() {
    commands().unban(alvo, ator, Fx.CTX);
    verify(users).ban(alvo, Optional.empty());
    verify(audit).record(eq("admin_unban"), eq(Optional.of(alvo)), eq(Fx.CTX), any());
  }

  @Test
  void alvo_inexistente_vira_404() {
    doThrow(new UserNotFoundException()).when(users).ban(eq(alvo), any());
    assertThatThrownBy(() -> commands().ban(alvo, ator, Fx.CTX))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
    verify(audit, never()).record(any(), any(), any(), any());
  }

  @Test
  void senha_curta_e_recusada_antes_de_qualquer_hash() {
    assertThatThrownBy(() -> commands().setPassword(alvo, new ClearPassword("curta"), ator, Fx.CTX))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(400);
              assertThat(e.getMessage()).contains("8 caractères");
            });
    verify(hasher, never()).hash(any());
  }

  @Test
  void senha_valida_so_grava_o_hash_e_revoga_tudo() {
    ClearPassword nova = new ClearPassword("MotDePasse#2026");
    when(hasher.hash(nova)).thenReturn(Fx.HASH);
    commands().setPassword(alvo, nova, ator, Fx.CTX);
    verify(users).setPassword(alvo, Fx.HASH, Optional.empty(), false);
    verify(audit).record(eq("admin_password_set"), eq(Optional.of(alvo)), eq(Fx.CTX), any());
  }

  @Test
  void delete_audita_e_alvo_ausente_e_404() {
    when(users.delete(alvo)).thenReturn(true);
    commands().delete(alvo, ator, Fx.CTX);
    verify(audit).record(eq("admin_delete"), eq(Optional.empty()), eq(Fx.CTX), any());

    UserId fantasma = new UserId(UUID.randomUUID());
    when(users.delete(fantasma)).thenReturn(false);
    assertThatThrownBy(() -> commands().delete(fantasma, ator, Fx.CTX))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(404));
  }
}
