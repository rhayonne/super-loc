package fr.habitafrance.auth.repository;

import java.time.Duration;

/** Purga de contas nunca confirmadas (função {@code app_fn.purge_unconfirmed_accounts}). */
public interface AccountPurgeRepository {
  /**
   * Remove, num lote, contas com e-mail NUNCA confirmado, sem senha, sem perfil e sem link válido,
   * criadas há mais de {@code olderThan}. Devolve só a contagem.
   *
   * @throws IllegalArgumentException se a janela for menor que 1 dia (o banco recusa)
   */
  int purgeUnconfirmed(Duration olderThan, int limit);
}
