package fr.habitafrance.compte.model;

import static org.assertj.core.api.Assertions.assertThat;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class TypeCompteTest {
  @Test
  void codigos_conhecidos_e_desconhecido_sem_privilegio() {
    assertThat(TypeCompte.fromCode("super_admin")).isEqualTo(TypeCompte.SUPER_ADMIN);
    assertThat(TypeCompte.fromCode("admin_groupe")).isEqualTo(TypeCompte.ADMIN_GROUPE);
    assertThat(TypeCompte.fromCode("xyz")).isEqualTo(TypeCompte.INCONNU);
    assertThat(TypeCompte.fromCode(null)).isEqualTo(TypeCompte.INCONNU);
    assertThat(TypeCompte.fromCode("")).isEqualTo(TypeCompte.INCONNU);
    assertThat(TypeCompte.INCONNU.isGestionnaire()).isFalse();
    assertThat(TypeCompte.INCONNU.isAdministrateur()).isFalse();
    assertThat(TypeCompte.INCONNU.isPlateforme()).isFalse();
  }

  @Test
  void quem_gerencia_quem_administra_e_quem_e_plataforma() {
    assertThat(TypeCompte.LOCATAIRE.isGestionnaire()).isFalse();
    assertThat(TypeCompte.PROPRIETAIRE.isGestionnaire()).isTrue();
    assertThat(TypeCompte.PROPRIETAIRE.isAdministrateur()).isFalse();
    assertThat(TypeCompte.ADMIN_GROUPE.isAdministrateur()).isTrue();
    assertThat(TypeCompte.SUPER_ADMIN.isAdministrateur()).isTrue();
    assertThat(TypeCompte.ADMIN_SYSTEME.isAdministrateur()).isFalse();
    assertThat(TypeCompte.ADMIN_SYSTEME.isPlateforme()).isTrue();
    assertThat(TypeCompte.SUPER_ADMIN.isPlateforme()).isTrue();
    assertThat(TypeCompte.ADMIN_GROUPE.isPlateforme()).isFalse();
    assertThat(TypeCompte.SUPER_ADMIN.code()).isEqualTo("super_admin");
  }

  @Test
  void profil_normaliza_nulos_e_nao_imprime_dado_pessoal() {
    UserId id = new UserId(UUID.randomUUID());
    Profil p =
        new Profil(
            id,
            null,
            null,
            null,
            true,
            OptionalLong.of(7),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    assertThat(p.email()).isEmpty();
    assertThat(p.fullName()).isEmpty();
    assertThat(p.phone()).isEmpty();
    assertThat(p.toString()).doesNotContain("@").contains(id.toString());
    Profil outro =
        new Profil(
            id,
            "a@b.fr",
            "A",
            "1",
            true,
            OptionalLong.of(7),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    assertThat(p.sameEntrepriseAs(outro)).isTrue();
    Profil semEntreprise =
        new Profil(
            id,
            "",
            "",
            "",
            true,
            OptionalLong.empty(),
            TypeCompte.LOCATAIRE,
            Optional.empty(),
            Optional.empty());
    assertThat(p.sameEntrepriseAs(semEntreprise)).isFalse();
    assertThat(semEntreprise.sameEntrepriseAs(p)).isFalse();
  }

  @Test
  void adminAction_parse() {
    assertThat(AdminAction.parse("ban")).contains(AdminAction.BAN);
    assertThat(AdminAction.parse("unban")).contains(AdminAction.UNBAN);
    assertThat(AdminAction.parse("set_password")).contains(AdminAction.SET_PASSWORD);
    assertThat(AdminAction.parse("delete")).isEmpty();
    assertThat(AdminAction.parse(null)).isEmpty();
  }
}
