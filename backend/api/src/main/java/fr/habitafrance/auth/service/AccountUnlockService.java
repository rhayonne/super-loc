package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;

/** Envia o link de desbloqueio à caixa REAL da conta, sempre em segundo plano. */
public interface AccountUnlockService {
  /**
   * Enfileira o envio e volta na hora: o tempo da requisição que disparou o desafio não depende de
   * a conta existir. Conta inexistente, banida ou sem senha: nada é enviado.
   */
  void sendUnlockLink(String account, ClientContext ctx);
}
