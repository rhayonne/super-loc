package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.RefreshToken;

/** POST /token?grant_type=refresh_token (rotação com detecção de reuso). */
public interface RefreshService {
  IssuedSession refresh(RefreshToken token, ClientContext ctx);
}
