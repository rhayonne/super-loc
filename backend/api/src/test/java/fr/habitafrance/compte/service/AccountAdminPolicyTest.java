package fr.habitafrance.compte.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.support.Pessoas;
import java.util.Optional;
import org.junit.jupiter.api.Test;

/** manage-user-auth: quem pode agir sobre quem (testes adversos de autorização). */
class AccountAdminPolicyTest {
  private final AccountAdminPolicy policy = new AccountAdminPolicy();

  private void recusa(Appelant caller, UserId alvo, Optional<Profil> perfil, String msg) {
    assertThatThrownBy(() -> policy.authorize(caller, alvo, perfil))
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo(msg);
            });
  }

  @Test
  void chamador_sem_perfil_e_recusado() {
    recusa(Pessoas.semPerfil(), Pessoas.novoId(), Optional.empty(), "Profil introuvable");
  }

  @Test
  void conta_desativada_mesmo_super_admin_e_recusada() {
    recusa(
        Pessoas.appelant(TypeCompte.SUPER_ADMIN, false, null),
        Pessoas.novoId(),
        Optional.empty(),
        "Interdit");
  }

  @Test
  void locataire_proprietaire_e_admin_systeme_nao_administram_contas() {
    for (TypeCompte t :
        new TypeCompte[] {
          TypeCompte.LOCATAIRE, TypeCompte.PROPRIETAIRE, TypeCompte.ADMIN_SYSTEME
        }) {
      recusa(Pessoas.appelant(t, true, 1L), Pessoas.novoId(), Optional.empty(), "Interdit");
    }
  }

  @Test
  void nao_age_sobre_a_propria_conta() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    recusa(sa, sa.id(), Optional.empty(), "Action impossible sur votre propre compte.");
  }

  @Test
  void super_admin_age_sobre_qualquer_um_mesmo_sem_perfil_do_alvo() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    assertThatCode(() -> policy.authorize(sa, Pessoas.novoId(), Optional.empty()))
        .doesNotThrowAnyException();
  }

  @Test
  void admin_groupe_so_locataire_ou_proprietaire_da_mesma_entreprise() {
    Appelant ag = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, 5L);
    UserId alvo = Pessoas.novoId();
    for (TypeCompte ok : new TypeCompte[] {TypeCompte.LOCATAIRE, TypeCompte.PROPRIETAIRE}) {
      assertThatCode(
              () -> policy.authorize(ag, alvo, Optional.of(Pessoas.profil(alvo, ok, true, 5L))))
          .doesNotThrowAnyException();
    }
    String fora = "Interdit — utilisateur hors de votre périmètre";
    // outra entreprise
    recusa(ag, alvo, Optional.of(Pessoas.profil(alvo, TypeCompte.LOCATAIRE, true, 6L)), fora);
    // sem entreprise
    recusa(ag, alvo, Optional.of(Pessoas.profil(alvo, TypeCompte.LOCATAIRE, true, null)), fora);
    // outro administrador da mesma entreprise
    for (TypeCompte admin :
        new TypeCompte[] {
          TypeCompte.ADMIN_GROUPE, TypeCompte.SUPER_ADMIN, TypeCompte.ADMIN_SYSTEME
        }) {
      recusa(ag, alvo, Optional.of(Pessoas.profil(alvo, admin, true, 5L)), fora);
    }
    // alvo inexistente
    recusa(ag, alvo, Optional.empty(), fora);
  }

  @Test
  void admin_groupe_sem_entreprise_nao_tem_perimetro() {
    Appelant ag = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, null);
    UserId alvo = Pessoas.novoId();
    recusa(
        ag,
        alvo,
        Optional.of(Pessoas.profil(alvo, TypeCompte.LOCATAIRE, true, null)),
        "Interdit — utilisateur hors de votre périmètre");
  }
}
