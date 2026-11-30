package fr.habitafrance.auth.service;

import fr.habitafrance.shared.scheduling.ScheduledTask;
import java.time.Duration;
import org.springframework.stereotype.Component;

/** Gancho do agendador (E10) para a purga: só delega; nada é agendado aqui. */
@Component
public class UnconfirmedAccountPurgeTask implements ScheduledTask {
  private final UnconfirmedAccountPurge purge;

  public UnconfirmedAccountPurgeTask(UnconfirmedAccountPurge purge) {
    this.purge = purge;
  }

  @Override
  public String name() {
    return "purge-unconfirmed-accounts";
  }

  @Override
  public Duration every() {
    return Duration.ofDays(1);
  }

  @Override
  public void run() {
    purge.purge();
  }
}
