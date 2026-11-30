package fr.habitafrance.notification.service;

import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;
import java.util.Optional;

/** {@code notify-rendezvous}: convite por e-mail de um rendez-vous da agenda. */
public interface RendezvousNoticeService {
  NotifyResult notifyRendezvous(AuthenticatedPrincipal who, long visiteId, Optional<String> mailTo);
}
