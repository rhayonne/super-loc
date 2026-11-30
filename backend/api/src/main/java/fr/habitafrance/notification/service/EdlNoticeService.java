package fr.habitafrance.notification.service;

import fr.habitafrance.notification.model.EdlNotice;
import fr.habitafrance.notification.model.NotifyResult;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/** {@code notify-edl}: e-mails de EDL e bail (destinatários derivados do EDL, não do corpo). */
public interface EdlNoticeService {
  NotifyResult notifyEdl(AuthenticatedPrincipal who, EdlNotice notice);
}
