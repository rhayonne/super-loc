package fr.habitafrance.temps_reel.repository;

import fr.habitafrance.temps_reel.model.SessionRef;
import java.util.Collection;
import java.util.Set;
import java.util.UUID;

/** Validade das sessões em LOTE (mesmas regras de {@code app_auth.session_valid}). */
public interface SessionStatusRepository {
  /** Ids (das sessões) que continuam válidas: normal, não revogada, usuário ativo. */
  Set<UUID> stillValid(Collection<SessionRef> sessions);
}
