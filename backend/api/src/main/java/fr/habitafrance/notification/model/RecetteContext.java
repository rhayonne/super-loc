package fr.habitafrance.notification.model;

import fr.habitafrance.auth.model.UserId;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;

/** Linha de Recettes (échéance) como a função send-quittance precisa: sem IBAN nem coordenadas. */
public record RecetteContext(
    UserId ownerId,
    Optional<UserId> locataireId,
    OptionalLong edlId,
    String sens,
    String notes,
    String statut,
    BigDecimal montant,
    Optional<BigDecimal> montantRecu,
    LocalDate dateEcheance,
    String immeubleName,
    String chambreName,
    String ownerFullName,
    List<UserId> tenantIds) {

  public RecetteContext {
    tenantIds = List.copyOf(tenantIds);
    notes = notes == null ? "" : notes;
  }
}
