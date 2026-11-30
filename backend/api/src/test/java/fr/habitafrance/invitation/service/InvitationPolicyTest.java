package fr.habitafrance.invitation.service;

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
import java.util.OptionalLong;
import org.junit.jupiter.api.Test;

/** Quem convida, reenvia o link a quem, anula convites e usa o diagnóstico (testes adversos). */
class InvitationPolicyTest {
  private final InvitationPolicy policy = new InvitationPolicy();

  private static Profil alvo(TypeCompte t, Long ent, UserId convidadoPor) {
    UserId id = Pessoas.novoId();
    return new Profil(
        id,
        id + "@example.fr",
        "Alvo",
        "",
        true,
        ent == null ? OptionalLong.empty() : OptionalLong.of(ent),
        t,
        Optional.ofNullable(convidadoPor),
        Optional.empty());
  }

  private void nega(Runnable r, String msg) {
    assertThatThrownBy(r::run)
        .isInstanceOfSatisfying(
            ApiException.class,
            e -> {
              assertThat(e.status()).isEqualTo(403);
              assertThat(e.getMessage()).isEqualTo(msg);
            });
  }

  @Test
  void so_gestor_ativo_convida() {
    nega(
        () -> policy.requireManager(Pessoas.appelant(TypeCompte.PROPRIETAIRE, false, null)),
        "Compte inactif.");
    nega(() -> policy.requireManager(Pessoas.semPerfil()), "Compte inactif.");
    for (TypeCompte t : new TypeCompte[] {TypeCompte.LOCATAIRE, TypeCompte.ADMIN_SYSTEME}) {
      nega(
          () -> policy.requireManager(Pessoas.appelant(t, true, null)),
          "Action réservée aux gestionnaires de comptes.");
    }
    for (TypeCompte t :
        new TypeCompte[] {
          TypeCompte.PROPRIETAIRE, TypeCompte.ADMIN_GROUPE, TypeCompte.SUPER_ADMIN
        }) {
      assertThatCode(() -> policy.requireManager(Pessoas.appelant(t, true, 1L)))
          .doesNotThrowAnyException();
    }
  }

  @Test
  void diagnostico_so_super_admin_ativo() {
    nega(
        () -> policy.requireSuperAdmin(Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, null)),
        "Réservé au super admin.");
    nega(
        () -> policy.requireSuperAdmin(Pessoas.appelant(TypeCompte.SUPER_ADMIN, false, null)),
        "Réservé au super admin.");
    assertThatCode(
            () -> policy.requireSuperAdmin(Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null)))
        .doesNotThrowAnyException();
  }

  @Test
  void proprietaire_so_reenvia_para_locatario_pendente_que_ele_convidou() {
    Appelant prop = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, 1L);
    String msg = "Vous n'avez pas autorité sur ce compte.";
    assertThatCode(
            () -> policy.requireMayResend(prop, alvo(TypeCompte.LOCATAIRE, null, prop.id()), true))
        .doesNotThrowAnyException();
    // já ativou: não reinicia a senha
    nega(
        () -> policy.requireMayResend(prop, alvo(TypeCompte.LOCATAIRE, null, prop.id()), false),
        msg);
    // convidado por outro bailleur
    nega(
        () ->
            policy.requireMayResend(prop, alvo(TypeCompte.LOCATAIRE, null, Pessoas.novoId()), true),
        msg);
    nega(() -> policy.requireMayResend(prop, alvo(TypeCompte.LOCATAIRE, null, null), true), msg);
    // alvo não é locataire (ex. outro admin que ele "convidou")
    nega(
        () -> policy.requireMayResend(prop, alvo(TypeCompte.SUPER_ADMIN, null, prop.id()), true),
        msg);
    // nem a si próprio
    Profil eu = Pessoas.profil(prop.id(), TypeCompte.LOCATAIRE, true, null);
    Profil euConvidado =
        new Profil(
            eu.id(),
            "",
            "",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.of(prop.id()),
            Optional.empty());
    nega(() -> policy.requireMayResend(prop, euConvidado, true), msg);
  }

  @Test
  void locatario_e_admin_sistema_nunca_reenviam() {
    for (TypeCompte t :
        new TypeCompte[] {TypeCompte.LOCATAIRE, TypeCompte.ADMIN_SYSTEME, TypeCompte.INCONNU}) {
      Appelant a = Pessoas.appelant(t, true, 1L);
      nega(
          () -> policy.requireMayResend(a, alvo(TypeCompte.LOCATAIRE, 1L, a.id()), true),
          "Vous n'avez pas autorité sur ce compte.");
    }
  }

  @Test
  void admin_groupe_membros_da_propria_entreprise_ou_convidados_pendentes() {
    Appelant ag = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, 5L);
    assertThatCode(
            () -> policy.requireMayResend(ag, alvo(TypeCompte.PROPRIETAIRE, 5L, null), false))
        .doesNotThrowAnyException();
    assertThatCode(() -> policy.requireMayResend(ag, alvo(TypeCompte.LOCATAIRE, 5L, null), false))
        .doesNotThrowAnyException();
    assertThatCode(() -> policy.requireMayResend(ag, alvo(TypeCompte.LOCATAIRE, 9L, ag.id()), true))
        .doesNotThrowAnyException();
    String msg = "Vous n'avez pas autorité sur ce compte.";
    nega(() -> policy.requireMayResend(ag, alvo(TypeCompte.LOCATAIRE, 9L, null), false), msg);
    nega(() -> policy.requireMayResend(ag, alvo(TypeCompte.SUPER_ADMIN, 5L, null), false), msg);
    nega(() -> policy.requireMayResend(ag, alvo(TypeCompte.ADMIN_GROUPE, 5L, null), false), msg);
    nega(() -> policy.requireMayResend(ag, alvo(TypeCompte.LOCATAIRE, 9L, ag.id()), false), msg);
  }

  @Test
  void super_admin_reenvia_a_qualquer_conta_menos_a_propria() {
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    assertThatCode(
            () -> policy.requireMayResend(sa, alvo(TypeCompte.PROPRIETAIRE, 3L, null), false))
        .doesNotThrowAnyException();
    Profil eu =
        new Profil(
            sa.id(),
            "",
            "",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.SUPER_ADMIN,
            Optional.empty(),
            Optional.empty());
    nega(() -> policy.requireMayResend(sa, eu, false), "Vous n'avez pas autorité sur ce compte.");
  }

  @Test
  void anular_convite_super_admin_admin_da_entreprise_ou_o_convidador() {
    String msg = "Vous ne pouvez supprimer que les invitations que vous avez émises.";
    Appelant sa = Pessoas.appelant(TypeCompte.SUPER_ADMIN, true, null);
    Appelant ag = Pessoas.appelant(TypeCompte.ADMIN_GROUPE, true, 5L);
    Appelant prop = Pessoas.appelant(TypeCompte.PROPRIETAIRE, true, 5L);
    assertThatCode(
            () -> policy.requireMayDeleteInvitation(sa, alvo(TypeCompte.LOCATAIRE, null, null)))
        .doesNotThrowAnyException();
    assertThatCode(
            () -> policy.requireMayDeleteInvitation(ag, alvo(TypeCompte.LOCATAIRE, 5L, null)))
        .doesNotThrowAnyException();
    assertThatCode(
            () ->
                policy.requireMayDeleteInvitation(
                    prop, alvo(TypeCompte.LOCATAIRE, null, prop.id())))
        .doesNotThrowAnyException();
    nega(() -> policy.requireMayDeleteInvitation(ag, alvo(TypeCompte.LOCATAIRE, 6L, null)), msg);
    nega(() -> policy.requireMayDeleteInvitation(ag, alvo(TypeCompte.SUPER_ADMIN, 5L, null)), msg);
    nega(
        () ->
            policy.requireMayDeleteInvitation(
                prop, alvo(TypeCompte.LOCATAIRE, 5L, Pessoas.novoId())),
        msg);
    nega(
        () ->
            policy.requireMayDeleteInvitation(prop, alvo(TypeCompte.PROPRIETAIRE, null, prop.id())),
        msg);
    Profil eu =
        new Profil(
            sa.id(),
            "",
            "",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.SUPER_ADMIN,
            Optional.empty(),
            Optional.empty());
    nega(() -> policy.requireMayDeleteInvitation(sa, eu), msg);
  }
}
