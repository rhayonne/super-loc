package fr.habitafrance.auth.repository;

import fr.habitafrance.auth.model.AuthUser;
import fr.habitafrance.auth.model.PasswordHash;
import fr.habitafrance.auth.model.SessionId;
import fr.habitafrance.auth.model.UserId;
import fr.habitafrance.shared.model.Email;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;

/** Usuários (app_auth.users) SOMENTE via funções SECURITY DEFINER: o papel app_api não tem DML. */
public interface UserRepository {

  /** create_user: aplica a lista branca de metadata no banco. */
  UserId create(Email email, PasswordHash hash, Map<String, String> meta, boolean needsCompletion);

  /** Cadastro público: e-mail NÃO confirmado (só um link de uso único o confirma). */
  UserId createUnconfirmed(Email email, PasswordHash hash, Map<String, String> meta);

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
