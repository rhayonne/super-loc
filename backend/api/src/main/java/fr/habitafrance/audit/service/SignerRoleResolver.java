package fr.habitafrance.audit.service;

import fr.habitafrance.audit.model.SignerRole;
import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.compte.model.Profil;
import fr.habitafrance.edl.model.EdlContext;
import java.util.Optional;
import org.springframework.stereotype.Component;

/**
 * O papel NÃO é uma declaração do cliente: deduz-se da relação real do chamador com o EDL. (Sem
 * isto um locataire poderia inscrever no registro de prova uma assinatura « proprietaire ».)
 */
@Component
public class SignerRoleResolver {

  public Optional<SignerRole> resolve(Appelant caller, EdlContext edl, boolean isPreneur) {
    if (edl.proprietaireId().equals(caller.id())) {
      return Optional.of(SignerRole.PROPRIETAIRE);
    }
    if (edl.locataireId().filter(caller.id()::equals).isPresent() || isPreneur) {
      return Optional.of(SignerRole.LOCATAIRE);
    }
    // membro da entreprise bailleresse (gestão delegada): assina do lado bailleur
    boolean mesmaEntreprise =
        edl.entrepriseId().isPresent()
            && caller
                .profil()
                .map(Profil::entrepriseId)
                .filter(e -> e.isPresent() && e.getAsLong() == edl.entrepriseId().getAsLong())
                .isPresent();
    return mesmaEntreprise ? Optional.of(SignerRole.PROPRIETAIRE) : Optional.empty();
  }
}
