package fr.habitafrance.auth.service;

import fr.habitafrance.auth.config.AuthProperties;
import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.InvitedAccount;
import fr.habitafrance.auth.model.OneTimeToken;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.TokenKind;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.OneTimeTokenRepository;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/**
 * Conta de convidado: a senha é aleatória e NINGUÉM a conhece (nunca é enviada); o dono define a
 * sua ao abrir o link de uso único (auditoria 11/2026: sem senha temporária em e-mail nem URL).
 */
@Service
public class DefaultInvitedAccountService implements InvitedAccountService {
  private final UserRepository users;
  private final OneTimeTokenRepository ott;
  private final PasswordHasher hasher;
  private final TokenGenerator tokens;
  private final AuditTrail audit;
  private final long ttlSeconds;

  public DefaultInvitedAccountService(
      UserRepository users,
      OneTimeTokenRepository ott,
      PasswordHasher hasher,
      TokenGenerator tokens,
      AuditTrail audit,
      AuthProperties props) {
    this.users = users;
    this.ott = ott;
    this.hasher = hasher;
    this.tokens = tokens;
    this.audit = audit;
    this.ttlSeconds = props.activationLinkTtlSeconds();
  }

  @Override
  public InvitedAccount create(
      Email email,
      Optional<String> fullName,
      Optional<String> phone,
      Optional<String> dateOfBirth,
      String invitedByName,
      String invitedByRole,
      UserId createdBy) {
    Map<String, String> meta = new LinkedHashMap<>();
    fullName.ifPresent(n -> meta.put("full_name", n));
    phone.ifPresent(p -> meta.put("phone", p));
    dateOfBirth.ifPresent(d -> meta.put("date_of_birth", d));
    meta.put("type_code", "locataire");
    meta.put("invited_by_name", invitedByName);
    meta.put("invited_by_role", invitedByRole);
    UserId id;
    try {
      id = users.create(email, hasher.hash(tokens.randomPassword()), meta, true);
    } catch (EmailAlreadyRegisteredException e) {
      throw new ApiException(ErrorCode.USER_ALREADY_EXISTS);
    } catch (PhoneAlreadyUsedException e) {
      throw new ApiException(ErrorCode.VALIDATION_FAILED, "Phone already used");
    }
    OneTimeToken token = issue(id, createdBy);
    audit.record(
        "invite", Optional.of(id), ClientContext.unknown(), Map.of("by", createdBy.toString()));
    return new InvitedAccount(id, email, fullName, token, ttlSeconds);
  }

  @Override
  public InvitedAccount reissue(UserId id, UserId createdBy) {
    AuthUser user =
        users
            .findById(id)
            .filter(u -> u.needsCompletion() && !u.isDeleted())
            .orElseThrow(
                () ->
                    new ApiException(
                        ErrorCode.VALIDATION_FAILED, "Account not pending activation"));
    OneTimeToken token = issue(id, createdBy);
    return new InvitedAccount(
        id,
        user.email(),
        Optional.ofNullable(user.displayMeta().get("full_name")),
        token,
        ttlSeconds);
  }

  @Override
  public InvitedAccount issueReset(UserId id, UserId createdBy) {
    AuthUser user =
        users
            .findById(id)
            .filter(u -> !u.isDeleted())
            .orElseThrow(() -> new ApiException(ErrorCode.NOT_FOUND, "Utilisateur introuvable."));
    OneTimeToken token = tokens.newOneTimeToken();
    ott.issue(
        id,
        TokenKind.RECOVERY,
        token.digest(),
        ttlSeconds,
        Optional.of(createdBy),
        Optional.empty());
    audit.record(
        "admin_reset_link",
        Optional.of(id),
        ClientContext.unknown(),
        Map.of("by", createdBy.toString()));
    return new InvitedAccount(
        id,
        user.email(),
        Optional.ofNullable(user.displayMeta().get("full_name")),
        token,
        ttlSeconds);
  }

  private OneTimeToken issue(UserId id, UserId createdBy) {
    OneTimeToken token = tokens.newOneTimeToken();
    ott.issue(
        id, TokenKind.INVITE, token.digest(), ttlSeconds, Optional.of(createdBy), Optional.empty());
    return token;
  }
}
