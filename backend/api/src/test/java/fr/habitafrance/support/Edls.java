package fr.habitafrance.support;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;

/** EDL de teste (sem banco). */
public final class Edls {
  private Edls() {}

  public static EdlContext base(UserId proprietaire, Optional<UserId> locataire) {
    return new EdlContext(
        42,
        "entree",
        "privative",
        "individuel",
        proprietaire,
        locataire,
        OptionalLong.empty(),
        "2026-12-01",
        "2026-12-05",
        "450.00",
        "doc:signatures/a.png",
        null,
        "2026-11-29T12:00:00.123456+00:00",
        null,
        false,
        false,
        "bailleur@example.fr",
        "Mme Dupont",
        "Résidence Soleil",
        "Chambre 3",
        locataire.map(List::of).orElse(List.of()),
        0);
  }
}
