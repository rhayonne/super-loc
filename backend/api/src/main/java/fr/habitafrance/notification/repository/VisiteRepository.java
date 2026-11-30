package fr.habitafrance.notification.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.model.VisiteContext;
import java.util.Optional;

public interface VisiteRepository {
  /** O chamador vê o rendez-vous? (RLS de {@code Visites}: só o dono). */
  boolean isVisibleTo(UserId caller, long visiteId);

  Optional<VisiteContext> context(long visiteId);

  void markNotified(long visiteId);
}
