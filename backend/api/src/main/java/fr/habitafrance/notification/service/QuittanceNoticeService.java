package fr.habitafrance.notification.service;

import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** {@code send-quittance}: « Votre quittance / reçu est disponible ». */
public interface QuittanceNoticeService {
  NotifyResult send(AuthenticatedPrincipal who, long recetteId, Optional<String> mailTo);
}
