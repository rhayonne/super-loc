package fr.habitafrance.edl.repository;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;
import java.util.Optional;

/**
 * Acesso aos états des lieux: visibilidade pela RLS do chamador; contexto por função de serviço.
 */
public interface EdlRepository {
  /** {@code true} se o usuário VÊ o EDL (política RLS de {@code etat_de_lieux}). */
  boolean isVisibleTo(UserId caller, long edlId);

  /**
   * Contexto completo (lido por {@code app_fn.edl_context}: só depois de checar a visibilidade).
   */
  Optional<EdlContext> context(long edlId);

  boolean isPreneur(long edlId, UserId user);

  /** Nº de EDL em nome do locataire (impede apagar a conta de quem tem contrato). */
  long contractCountOf(UserId tenant);
}
