package fr.habitafrance.edl.service;

import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.edl.model.EdlContext;

/**
 * Porta de entrada aos états des lieux para as demais funcionalidades: a decisão « o chamador pode
 * ver este EDL? » é SEMPRE da RLS (nunca reimplementada em Java).
 */
public interface EdlAccess {
  /**
   * Contexto do EDL se o chamador o vê (RLS); senão 403 (e 404 se o EDL sumiu entre as duas
   * leituras).
   */
  EdlContext visibleContext(UserId caller, long edlId);

  boolean isPreneur(long edlId, UserId user);

  long contractCountOf(UserId tenant);
}
