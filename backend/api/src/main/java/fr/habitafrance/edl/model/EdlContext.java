package fr.habitafrance.edl.model;

import fr.habitafrance.auth.model.UserId;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;

/**
 * Tudo o que e-mails e a prova de assinatura precisam de um état des lieux. Os campos {@code *Text}
 * guardam o valor como o PostgREST o devolvia (base da impressão digital).
 */
public record EdlContext(
    long id,
    String typeEdl,
    String partie,
    String typeBail,
    UserId proprietaireId,
    Optional<UserId> locataireId,
    OptionalLong entrepriseId,
    String dateEtatLieuxText,
    String dateDebutBailText,
    String montantText,
    String proprietaireSignatureUrl,
    String locataireSignatureUrl,
    String proprietaireSignedAtText,
    String locataireSignedAtText,
    boolean bailSignedByProprietaire,
    boolean bailSignedByLocataire,
    String ownerEmail,
    String ownerFullName,
    String immeubleName,
    String chambreName,
    List<UserId> tenantIds,
    int nbEcheances) {

  public EdlContext {
    tenantIds = List.copyOf(tenantIds);
    ownerEmail = ownerEmail == null ? "" : ownerEmail;
    ownerFullName = ownerFullName == null ? "" : ownerFullName;
    immeubleName = immeubleName == null ? "" : immeubleName;
    chambreName = chambreName == null ? "" : chambreName;
  }

  public boolean isSortie() {
    return "sortie".equals(typeEdl);
  }

  public boolean isCommune() {
    return "commune".equals(partie);
  }

  /** « Résidence Les Tilleuls · Chambre Rue » (parties communes: só o immeuble). */
  public String bienLabel() {
    return immeubleName.isEmpty()
        ? chambreName
        : chambreName.isEmpty() ? immeubleName : immeubleName + " · " + chambreName;
  }

  @Override
  public String toString() {
    return "EdlContext[" + id + "]";
  }
}
