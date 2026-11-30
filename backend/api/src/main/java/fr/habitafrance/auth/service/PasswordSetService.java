package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/**
 * POST /password/set — a PRIMEIRA senha da conta, definida pelo dono da caixa de e-mail depois de
 * abrir o link de confirmação. Só existe nesta rota (o /signup nunca recebe senha).
 */
public interface PasswordSetService {
  /** Devolve uma sessão NORMAL nova; a sessão limitada e todos os links pendentes morrem. */
  IssuedSession set(AuthenticatedPrincipal who, ClearPassword password, ClientContext ctx);
}
