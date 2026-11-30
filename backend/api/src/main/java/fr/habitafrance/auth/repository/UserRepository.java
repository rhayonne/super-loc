package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.SignupOutcome;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;

/** Usuários (app_auth.users) SOMENTE via funções SECURITY DEFINER: o papel app_api não tem DML. */
public interface UserRepository {

  /** create_user: aplica a lista branca de metadata no banco. */
  UserId create(Email email, PasswordHash hash, Map<String, String> meta, boolean needsCompletion);

  /**
   * Cadastro público (signup_pending): SÓ o e-mail e a metadata permitida. A conta nasce sem senha
   * e sem e-mail confirmado; quem já existe é reconhecido sem que nada mude.
   */
  SignupOutcome registerPending(Email email, Map<String, String> meta);

  /**
   * password_first_set: a PRIMEIRA senha, atômica e única (só sessão limitada válida do próprio
   * usuário, e-mail confirmado, conta sem senha). Falso = recusado, nada mudou.
   */
  boolean setFirstPassword(UserId id, SessionId limitedSession, PasswordHash hash);

  /** login_lookup: não traz e-mail/datas de exibição. */
  Optional<AuthUser> findForLogin(Email email);

  /** user_lookup. */
  Optional<AuthUser> findById(UserId id);

  void recordLoginSuccess(UserId id);

  /** password_set: revoga as OUTRAS sessões e invalida links pendentes. */
  void setPassword(
      UserId id, PasswordHash hash, Optional<SessionId> keepSession, boolean clearNeedsCompletion);

  /** profile_update: o banco só aplica full_name. */
  void updateProfile(UserId id, Map<String, String> data);

  void ban(UserId id, Optional<Instant> until);

  boolean delete(UserId id);
}
