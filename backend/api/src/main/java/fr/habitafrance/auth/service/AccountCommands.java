package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.UserId;

/**
 * Operações administrativas sobre contas (ban, senha, apagar). A AUTORIZAÇÃO de quem pode pedir é
 * decidida antes, por quem chama (módulo {@code compte}); aqui só se executa e se audita.
 */
public interface AccountCommands {
  /** Bloqueia a conta por ~100 anos e revoga todas as sessões. */
  void ban(UserId target, UserId actor, ClientContext ctx);

  /** Desbloqueia (não ressuscita sessões revogadas). */
  void unban(UserId target, UserId actor, ClientContext ctx);

  /** Define a senha (≥ 8): revoga TODAS as sessões e os links pendentes. */
  void setPassword(UserId target, ClearPassword password, UserId actor, ClientContext ctx);

  /** Apaga a conta (cascata nos dados ligados por FK). */
  void delete(UserId target, UserId actor, ClientContext ctx);
}
