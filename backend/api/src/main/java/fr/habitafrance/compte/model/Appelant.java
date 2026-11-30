package fr.habitafrance.compte.model;

import fr.habitafrance.auth.model.UserId;
import java.util.Optional;

/**
 * Quem chama uma função: identidade provada pelo NOSSO JWT + sessão válida ({@code id}, {@code
 * email} de {@code app_auth}) e o perfil de negócio, se existir.
 */
public record Appelant(UserId id, String email, Optional<Profil> profil) {

  public TypeCompte type() {
    return profil.map(Profil::type).orElse(TypeCompte.INCONNU);
  }

  public boolean isActive() {
    return profil.map(Profil::active).orElse(false);
  }

  public String fullName() {
    return profil.map(Profil::fullName).orElse("");
  }

  /** Ativo E com um tipo que gerencia contas (proprietaire / admin_groupe / super_admin). */
  public boolean isActiveGestionnaire() {
    return isActive() && type().isGestionnaire();
  }

  @Override
  public String toString() {
    return "Appelant[" + id + ", " + type() + "]";
  }
}
