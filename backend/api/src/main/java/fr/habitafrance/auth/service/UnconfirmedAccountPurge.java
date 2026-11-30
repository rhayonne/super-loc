package fr.habitafrance.auth.service;

/** Purga de contas que se cadastraram e nunca confirmaram o e-mail (decisão 30/11/2026). */
public interface UnconfirmedAccountPurge {
  /** Uma rodada completa (vários lotes, com teto). Devolve só QUANTAS contas foram removidas. */
  int purge();
}
