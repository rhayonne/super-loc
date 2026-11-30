package fr.habitafrance.auth.service;

/**
 * Teto de falhas POR CONTA contra ataque distribuído (decisão 30/11, E4c). Conta pela string do
 * e-mail, exista a conta ou não (nenhum oráculo de existência). Depois de N falhas somadas de IPs
 * diferentes na janela, a conta fica « em desafio »: o login recusa TUDO (inclusive a senha certa)
 * até o dono provar a caixa de e-mail. O desafio não expira com o tempo (esperar não adianta ao
 * atacante nem trava o dono: o link do e-mail o desfaz na hora).
 */
public interface AccountFailureCap {
  /** A conta está em desafio? */
  boolean isChallenged(String account);

  /** Registra uma falha; devolve true UMA ÚNICA vez: na falha que dispara o desafio. */
  boolean recordFailure(String account, String ip);

  /** O dono provou a caixa (link de desbloqueio ou de recuperação): conta volta ao normal. */
  void clear(String account);

  /** Esquece tudo (testes). */
  void reset();
}
