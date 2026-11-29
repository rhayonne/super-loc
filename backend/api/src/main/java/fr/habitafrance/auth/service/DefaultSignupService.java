package fr.habitafrance.auth.service;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.ClearPassword;
import fr.habitafrance.auth.model.ClientContext;
import fr.habitafrance.auth.model.EmailAlreadyRegisteredException;
import fr.habitafrance.auth.model.IssuedSession;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.PasswordRules;
import fr.habitafrance.auth.model.PhoneAlreadyUsedException;
import fr.habitafrance.auth.model.SessionOrigin;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.auth.repository.UserRepository;
import fr.habitafrance.shared.error.ApiException;
import fr.habitafrance.shared.error.ErrorCode;
import fr.habitafrance.shared.model.Email;
import fr.habitafrance.shared.model.InvalidEmailException;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Service;

/**
 * Cadastro público. A lista branca de metadata (type_code só locataire/proprietaire) é aplicada
 * pelo banco em create_user; aqui nada que venha do corpo decide papel nenhum.
 */
@Service
public class DefaultSignupService implements SignupService {
  private final UserRepository users;
  private final PasswordHasher hasher;
  private final SessionOpener opener;
  private final AuditTrail audit;

  public DefaultSignupService(
      UserRepository users, PasswordHasher hasher, SessionOpener opener, AuditTrail audit) {
    this.users = users;
    this.hasher = hasher;
    this.opener = opener;
    this.audit = audit;
  }

  @Override
  public IssuedSession signup(
      String rawEmail, ClearPassword password, Map<String, String> meta, ClientContext ctx) {
    List<String> motivos = PasswordRules.violations(password);
    if (!motivos.isEmpty()) {
      throw new ApiException(
          ErrorCode.WEAK_PASSWORD, Map.of("weak_password", Map.of("reasons", motivos)));
    }
    Email email;
    try {
      email = Email.of(rawEmail);
    } catch (InvalidEmailException e) {
      throw new ApiException(ErrorCode.EMAIL_ADDRESS_INVALID);
    }
    PasswordHash hash =
        hasher.hash(password); // antes de tocar no banco: duplicado gasta o mesmo tempo
    UserId id;
    try {
      id = users.create(email, hash, meta, false);
    } catch (EmailAlreadyRegisteredException e) {
      throw new ApiException(ErrorCode.USER_ALREADY_EXISTS);
    } catch (PhoneAlreadyUsedException e) {
      throw new ApiException(ErrorCode.UNEXPECTED_FAILURE, "Database error saving new user");
    }
    AuthUser user =
        users.findById(id).orElseThrow(() -> new ApiException(ErrorCode.UNEXPECTED_FAILURE));
    IssuedSession session = opener.open(user, SessionOrigin.SIGNUP, ctx);
    audit.record("signup", Optional.of(id), ctx, Map.of());
    return session;
  }
}
