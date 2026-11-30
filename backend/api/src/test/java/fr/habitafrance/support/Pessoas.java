package fr.habitafrance.support;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.compte.model.TypeCompte;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;

/** Atores prontos para os testes unitários das funções (sem banco). */
public final class Pessoas {
  private Pessoas() {}

  public static UserId novoId() {
    return new UserId(UUID.randomUUID());
  }

  public static Profil profil(UserId id, TypeCompte tipo, boolean ativo, Long entreprise) {
    return new Profil(
        id,
        id + "@example.fr",
        "Nom " + tipo,
        "",
        ativo,
        entreprise == null ? OptionalLong.empty() : OptionalLong.of(entreprise),
        tipo,
        Optional.empty(),
        Optional.empty());
  }

  public static Appelant appelant(TypeCompte tipo, boolean ativo, Long entreprise) {
    UserId id = novoId();
    return new Appelant(id, id + "@example.fr", Optional.of(profil(id, tipo, ativo, entreprise)));
  }

  public static Appelant semPerfil() {
    UserId id = novoId();
    return new Appelant(id, id + "@example.fr", Optional.empty());
  }
}
