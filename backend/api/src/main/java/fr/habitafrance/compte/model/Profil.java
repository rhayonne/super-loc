package fr.habitafrance.compte.model;

import fr.habitafrance.auth.model.UserId;
import java.time.Instant;
import java.util.Optional;
import java.util.OptionalLong;

/**
 * Perfil de negócio de um usuário ({@code Users_Client}). Dado pessoal: o {@code toString} não o
 * imprime.
 */
public record Profil(
    UserId id,
    String email,
    String fullName,
    String phone,
    boolean active,
    OptionalLong entrepriseId,
    TypeCompte type,
    Optional<UserId> invitedBy,
    Optional<Instant> createdAt) {

  public Profil {
    email = email == null ? "" : email;
    fullName = fullName == null ? "" : fullName;
    phone = phone == null ? "" : phone;
  }

  /** Mesma entreprise (as duas devem existir). */
  public boolean sameEntrepriseAs(Profil other) {
    return entrepriseId.isPresent()
        && other.entrepriseId.isPresent()
        && entrepriseId.getAsLong() == other.entrepriseId.getAsLong();
  }

  @Override
  public String toString() {
    return "Profil[" + id + ", " + type + "]";
  }
}
