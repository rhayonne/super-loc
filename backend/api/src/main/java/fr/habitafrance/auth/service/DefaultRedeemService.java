package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.OttRedemption;
import fr.habitafrance.auth.model.RedeemResult;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/** Mensagem única para reuso, expirado, substituído, tipo errado e banido: nada a distinguir. */
@Service
public class DefaultRedeemService implements RedeemService {
  private final OneTimeTokenRepository ott;
  private final UserRepository users;
  private final SessionOpener opener;
  private final AuditTrail audit;

  public DefaultRedeemService(
      OneTimeTokenRepository ott, UserRepository users, SessionOpener opener, AuditTrail audit) {
    this.ott = ott;
    this.users = users;
    this.opener = opener;
    this.audit = audit;
  }

  @Override
  public RedeemResult redeem(OneTimeToken token, Optional<TokenKind> kind, ClientContext ctx) {
    OttRedemption r =
        ott.redeem(token.digest(), kind).orElseThrow(() -> new ApiException(ErrorCode.OTP_EXPIRED));
    AuthUser user =
        users.findById(r.userId()).orElseThrow(() -> new ApiException(ErrorCode.OTP_EXPIRED));
    IssuedSession session = opener.open(user, SessionOrigin.from(r.kind()), ctx);
    audit.record("redeem", Optional.of(user.id()), ctx, Map.of("kind", r.kind().code()));
    return new RedeemResult(session, r.kind(), r.needsCompletion());
  }
}
