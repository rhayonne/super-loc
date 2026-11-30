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

/**
 * Mensagem única para reuso, expirado, substituído, tipo errado e banido: nada a distinguir. O link
 * de confirmação abre uma sessão LIMITADA (só define a primeira senha); o de desbloqueio e o de
 * recuperação desfazem o desafio por falhas (teto por conta).
 */
@Service
public class DefaultRedeemService implements RedeemService {
  private final OneTimeTokenRepository ott;
  private final UserRepository users;
  private final SessionOpener opener;
  private final AuditTrail audit;
  private final AccountFailureCap cap;

  public DefaultRedeemService(
      OneTimeTokenRepository ott,
      UserRepository users,
      SessionOpener opener,
      AuditTrail audit,
      AccountFailureCap cap) {
    this.ott = ott;
    this.users = users;
    this.opener = opener;
    this.audit = audit;
    this.cap = cap;
  }

  @Override
  public RedeemResult redeem(OneTimeToken token, Optional<TokenKind> kind, ClientContext ctx) {
    OttRedemption r =
        ott.redeem(token.digest(), kind).orElseThrow(() -> new ApiException(ErrorCode.OTP_EXPIRED));
    AuthUser user =
        users.findById(r.userId()).orElseThrow(() -> new ApiException(ErrorCode.OTP_EXPIRED));
    if (r.kind() == TokenKind.CONFIRMATION && user.passwordHash().isPresent()) {
      // link de confirmação velho de conta que já definiu a senha (por recuperação): não há mais o
      // que
      // escolher; nenhuma sessão, mesma mensagem de qualquer link morto
      throw new ApiException(ErrorCode.OTP_EXPIRED);
    }
    if (r.kind() == TokenKind.LOGIN_UNLOCK || r.kind() == TokenKind.RECOVERY) {
      cap.clear(user.email().value()); // quem provou a caixa de e-mail desfaz o desafio da conta
    }
    IssuedSession session = opener.open(user, SessionOrigin.from(r.kind()), ctx);
    audit.record("redeem", Optional.of(user.id()), ctx, Map.of("kind", r.kind().code()));
    return new RedeemResult(session, r.kind(), r.needsCompletion());
  }
}
