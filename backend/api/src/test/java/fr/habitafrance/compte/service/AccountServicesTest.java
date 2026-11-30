package fr.habitafrance.compte.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.service.AccountCommands;
import fr.habitafrance.compte.model.AdminAction;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.compte.repository.ProfilRepository;
import fr.habitafrance.edl.service.EdlAccess;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import fr.habitafrance.support.Pessoas;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class AccountServicesTest {
  @Mock CallerResolver callers;
  @Mock ProfilRepository profils;
  @Mock AccountCommands commands;
  @Mock EdlAccess edls;

  private final ClientContext ctx = new ClientContext("203.0.113.9", "JUnit");
  private final AuthenticatedPrincipal who =
      new AuthenticatedPrincipal(UUID.randomUUID(), UUID.randomUUID());

  private AccountAdminService admin() {
    return new DefaultAccountAdminService(callers, profils, new AccountAdminPolicy(), commands);
  }

  @Test
  void ban_unban_e_senha_delegam_aos_comandos_com_o_ator() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    UserId alvo = Pessoas.novoId();
    when(callers.resolve(who)).thenReturn(sa);
    when(profils.find(alvo)).thenReturn(Optional.empty());

    admin().manage(who, alvo, AdminAction.BAN, Optional.empty(), ctx);
    admin().manage(who, alvo, AdminAction.UNBAN, Optional.empty(), ctx);
    ClearPassword nova = new ClearPassword("MotDePasse#2026");
    admin().manage(who, alvo, AdminAction.SET_PASSWORD, Optional.of(nova), ctx);

    verify(commands).ban(alvo, sa.id(), ctx);
    verify(commands).unban(alvo, sa.id(), ctx);
    verify(commands).setPassword(alvo, nova, sa.id(), ctx);
  }

  @Test
  void set_password_sem_senha_e_400_e_nao_chama_o_comando() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    UserId alvo = Pessoas.novoId();
    when(callers.resolve(who)).thenReturn(sa);
    when(profils.find(alvo)).thenReturn(Optional.empty());
    assertThatThrownBy(
            () -> admin().manage(who, alvo, AdminAction.SET_PASSWORD, Optional.empty(), ctx))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(400));
    verifyNoInteractions(commands);
  }

  @Test
  void sem_autorizacao_nenhum_comando_e_executado() {
    Appelant prop = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, 1L);
    UserId alvo = Pessoas.novoId();
    when(callers.resolve(who)).thenReturn(prop);
    when(profils.find(alvo)).thenReturn(Optional.empty());
    assertThatThrownBy(() -> admin().manage(who, alvo, AdminAction.BAN, Optional.empty(), ctx))
        .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.status()).isEqualTo(403));
    verifyNoInteractions(commands);
  }

  @Test
  void delete_account_apaga_a_propria_conta_sem_contratos() {
    Appelant eu = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(eu);
    when(edls.contractCountOf(eu.id())).thenReturn(0L);
    new DefaultAccountDeletionService(callers, edls, commands).deleteOwnAccount(who, ctx);
    verify(commands).delete(eu.id(), eu.id(), ctx);
  }

  @Test
  void delete_account_com_contrato_e_400_e_nao_apaga() {
    Appelant eu = Pessoas.appelant(TypeCompte.LOCATAIRE, true, null);
    when(callers.resolve(who)).thenReturn(eu);
    when(edls.contractCountOf(eu.id())).thenReturn(2L);
    assertThatThrownBy(
            () ->
                new DefaultAccountDeletionService(callers, edls, commands)
                    .deleteOwnAccount(who, ctx))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(400);
              assertThat(e.getMessage()).startsWith("Impossible de supprimer");
            });
    verify(commands, never()).delete(any(), any(), any());
  }
}
