package fr.habitafrance.notification.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.notification.model.RecetteContext;
import java.util.Optional;

public interface RecetteMailRepository {
  /** O chamador vê a linha? (RLS de {@code Recettes}). */
  boolean isVisibleTo(UserId caller, long recetteId);

  Optional<RecetteContext> context(long recetteId);

  /** Reserva atômica: 1 envio por (linha, documento) a cada 24 h. {@code false} = já enviado. */
  boolean claim(long recetteId, String docType);

  /** Devolve a reserva (o SMTP falhou: o bailleur pode tentar de novo). */
  void release(long recetteId, String docType);
}
