package fr.habitafrance.notification.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** {@code notify-activation}: avisa um proprietaire que a administração ativou a conta dele. */
public interface AccountActivationNoticeService {
  NotifyResult notifyActivated(AuthenticatedPrincipal who, UserId target);
}
