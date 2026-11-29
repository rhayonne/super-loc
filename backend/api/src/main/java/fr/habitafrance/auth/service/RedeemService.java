package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.RedeemResult;
import fr.habitafrance.auth.model.TokenKind;
import java.util.Optional;

/** POST /redeem: consome um token de uso único e abre uma sessão. */
public interface RedeemService {
  RedeemResult redeem(OneTimeToken token, Optional<TokenKind> kind, ClientContext ctx);
}
