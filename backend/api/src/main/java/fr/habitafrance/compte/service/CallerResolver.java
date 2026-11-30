package fr.habitafrance.compte.service;

import fr.habitafrance.compte.model.Appelant;
import fr.habitafrance.shared.security.AuthenticatedPrincipal;

/**
 * Transforma o JWT verificado em um {@link Appelant}: a sessão precisa estar VÁLIDA agora (o hook
 * do PostgREST não roda nestas rotas), senão 401.
 */
public interface CallerResolver {
  Appelant resolve(AuthenticatedPrincipal who);
}
