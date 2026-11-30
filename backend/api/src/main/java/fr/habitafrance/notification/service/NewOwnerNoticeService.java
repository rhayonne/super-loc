package fr.habitafrance.notification.service;

import fr.habitafrance.notification.model.NotifyResult;

/** {@code notify-proprietaire} (rota PÚBLICA, roda logo após o signup, antes de existir sessão). */
public interface NewOwnerNoticeService {
  NotifyResult notify(String email, String note, String ip);
}
