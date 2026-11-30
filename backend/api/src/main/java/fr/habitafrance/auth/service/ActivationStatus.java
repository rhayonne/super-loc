package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.UserId;
import java.util.Collection;
import java.util.Set;

/**
 * Quais contas ainda não concluíram o cadastro (convite nunca aberto: {@code needs_completion}).
 */
public interface ActivationStatus {
  Set<UserId> pending(Collection<UserId> ids);
}
